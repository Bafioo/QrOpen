#include "server.h"
#include "civetweb.h"
#include "assets.h"
#include <ctype.h>
#include <inttypes.h>
#include <stdlib.h>
#include <string.h>
#define MAX_UPLOAD 100000000
#define SESSION_BUDGET 1000000000
#define CHUNK 65536

static void headers(struct mg_connection *c, int code, const char *type, int64_t length) {
    mg_printf(c,"HTTP/1.1 %d %s\r\nContent-Type: %s\r\n"
        "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n"
        "Referrer-Policy: no-referrer\r\nConnection: close\r\n"
        "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; "
        "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'\r\n",
        code, mg_get_response_code_text(c,code), type);
    if (length >= 0) mg_printf(c,"Content-Length: %" PRId64 "\r\n",length);
}
static int message(struct mg_connection *c, int code, const char *body) {
    headers(c,code,"text/plain; charset=utf-8",(int64_t)strlen(body));
    mg_printf(c,"\r\n%s",body);
    return code;
}
static void activity(Session *s, const char *verb, const char *name) {
    snprintf(s->last,sizeof(s->last),"%s %s",verb,name);
}
static int valid_name(const char *s, size_t length) {
    if (!length || length > 180 || strlen(s) != length || s[0]=='.' ||
        s[length-1]==' ' || s[length-1]=='.') return 0;
    for (size_t i=0; i<length; ++i)
        if ((unsigned char)s[i]<32 || s[i]==127 || strchr("/\\:\"<>|?*",s[i])) return 0;
    /* Windows device names apply even when followed by an extension. */
    size_t n=strcspn(s,".");
    while (n && s[n-1]==' ') --n;
    char stem[16]={0};
    if (n < sizeof(stem)) {
        for (size_t i=0;i<n;++i) stem[i]=(char)toupper((unsigned char)s[i]);
        if (!strcmp(stem,"CON") || !strcmp(stem,"AUX") || !strcmp(stem,"NUL") ||
            !strcmp(stem,"PRN") || !strcmp(stem,"CONIN$") || !strcmp(stem,"CONOUT$")) return 0;
        if ((!strncmp(stem,"LPT",3) || !strncmp(stem,"COM",3)) &&
            (isdigit((unsigned char)stem[3]) || (unsigned char)stem[3]>=128)) return 0;
    }
    return 1;
}
static char *join_path(const char *dir, const char *name) {
    size_t size=strlen(dir)+strlen(name)+2;
    char *path=malloc(size);
    if (path) snprintf(path,size,"%s/%s",dir,name);
    return path;
}
static int receive_file(struct mg_connection *c, Session *s) {
    const struct mg_request_info *r=mg_get_request_info(c);
    struct mg_context *ctx=mg_get_context(c);
    if (r->content_length<0 || r->content_length>MAX_UPLOAD || mg_get_header(c,"Transfer-Encoding"))
        return message(c,413,"Maximum 100 MB per file. A known file size is required.");
    const char *raw=mg_get_header(c,"X-Filename");
    char name[192];
    int n=raw ? mg_url_decode(raw,(int)strlen(raw),name,sizeof(name),0) : -1;
    if (n<0 || !valid_name(name,(size_t)n)) return message(c,400,"Unsupported file name.");
    mg_lock_context(ctx);
    int room=s->received_count < 1024 && s->accepted+r->content_length<=SESSION_BUDGET;
    if (room) { ++s->received_count; s->accepted+=r->content_length; }
    mg_unlock_context(ctx);
    if (!room) return message(c,413,"Session limit reached (1 GB or 1024 files).");

    char nonce[33], tempname[48], final[224];
    char *temp=NULL;
    FILE *f=NULL;
    int committed=0;
    if (random_hex(nonce,16)) {
        snprintf(tempname,sizeof(tempname),".qropen-%s.part",nonce);
        temp=join_path(s->destination,tempname);
        if (temp) f=new_partial(temp);
    }
    if (f) {
        char buf[CHUNK];
        int64_t left=r->content_length;
        while (left>0) {
            int got=mg_read(c,buf,left<CHUNK?(size_t)left:CHUNK);
            if (got<=0 || fwrite(buf,1,(size_t)got,f)!=(size_t)got) break;
            left-=got;
        }
        int closed=fclose(f);
        const char *dot=strrchr(name,'.');
        if (!dot) dot=name+strlen(name);
        if (!left && !closed) {
            for (int i=0;i<10000;++i) {
                if (i) snprintf(final,sizeof(final),"%.*s (%d)%s",(int)(dot-name),name,i,dot);
                else snprintf(final,sizeof(final),"%s",name);
                char *to=join_path(s->destination,final);
                int result=to ? publish(temp,to) : -1;
                free(to);
                if (result) { committed=result>0; break; }
            }
        }
        remove_partial(temp); /* Only the request that created this temp owns it. */
    }
    free(temp);
    mg_lock_context(ctx);
    if (!committed) { --s->received_count; s->accepted-=r->content_length; }
    else activity(s,"Received",final);
    mg_unlock_context(ctx);
    return committed ? message(c,201,"Received") : message(c,500,"Could not save this file.");
}

static int download(struct mg_connection *c, Session *s, const char *id) {
    char *end=NULL;
    if (!*id || !isdigit((unsigned char)*id)) return message(c,404,"Not found");
    long index=strtol(id,&end,10);
    if (*end || index<0 || index>=s->count) return message(c,404,"Not found");
    SharedFile *f=&s->files[index];
    char encoded[3072];
    if (mg_url_encode(f->name,encoded,sizeof(encoded))<0) return message(c,500,"File name too long");
    const size_t capacity=256*1024;
    char *buf=malloc(capacity);
    if (!buf) return message(c,503,"Server busy");
    headers(c,200,"application/octet-stream",f->size);
    mg_printf(c,"Content-Disposition: attachment; filename*=UTF-8''%s\r\n\r\n",encoded);
    struct mg_context *ctx=mg_get_context(c);
    int64_t offset=0;
    while (offset<f->size) {
        size_t want=(uint64_t)(f->size-offset)<capacity?(size_t)(f->size-offset):capacity;
#ifdef _WIN32
        mg_lock_context(ctx);
#endif
        int n=read_at(f->file,offset,buf,want);
#ifdef _WIN32
        mg_unlock_context(ctx);
#endif
        if (n<=0 || mg_write(c,buf,(size_t)n)!=n) break;
        offset+=n;
    }
    free(buf);
    if (offset != f->size) return 200;
    mg_lock_context(ctx);
    activity(s,"Sent",f->name);
    mg_unlock_context(ctx);
    return 200;
}
static int request(struct mg_connection *c) {
    const struct mg_request_info *r=mg_get_request_info(c);
    Session *s=r->user_data;
    size_t prefix=strlen(s->prefix);
    if (!r->local_uri || strncmp(r->local_uri,s->prefix,prefix)) return message(c,404,"Not found");
    const char *route=r->local_uri+prefix;
    if (!strcmp(r->request_method,"POST") && s->destination && !strcmp(route,"upload"))
        return receive_file(c,s);
    if (strcmp(r->request_method,"GET")) return message(c,404,"Not found");
    if (!s->destination && !strncmp(route,"files/",6)) return download(c,s,route+6);
    if (!strcmp(route,"items")) {
        headers(c,200,"text/plain; charset=utf-8",-1);
        mg_printf(c,"\r\n%s\n",s->destination?"receive":"send");
        for (int i=0;i<s->count;++i) {
            char encoded[3072];
            if (mg_url_encode(s->files[i].name,encoded,sizeof(encoded))>=0)
                mg_printf(c,"%d\t%" PRId64 "\t%s\n",i,s->files[i].size,encoded);
        }
        return 200;
    }
    const char *body,*type;
    if (!*route) { body=mobile_html; type="text/html; charset=utf-8"; }
    else if (!strcmp(route,"app.js")) { body=mobile_js; type="text/javascript"; }
    else if (!strcmp(route,"app.css")) { body=mobile_css; type="text/css"; }
    else return message(c,404,"Not found");
    headers(c,200,type,(int64_t)strlen(body));
    mg_printf(c,"\r\n");
    mg_write(c,body,strlen(body));
    return 200;
}
int session_listen(Session *s, const char *address) {
    char binding[80],token[49];
    if (!random_hex(token,24)) return 0;
    snprintf(s->prefix,sizeof(s->prefix),"/%s/",token);
    snprintf(binding,sizeof(binding),"%s:0",address);
    const char *opts[]={"listening_ports",binding,"num_threads","4","request_timeout_ms","10000",NULL};
    struct mg_callbacks callbacks={0};
    callbacks.begin_request=request;
    s->http=mg_start(&callbacks,s,opts);
    struct mg_server_port port;
    if (!s->http || mg_get_server_ports(s->http,1,&port)!=1) return 0;
    s->port=port.port;
    return 1;
}
void session_stop(Session *s) {
    if (s->http) mg_stop(s->http);
    for (int i=0;i<s->count;++i) {
        fclose(s->files[i].file);
        free(s->files[i].name);
    }
    free(s->destination);
    memset(s,0,sizeof(*s));
}
