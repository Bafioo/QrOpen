#include <sys/stat.h>
#include "server.h"
#include "civetweb.h"
#include "qrcodegen.h"
#include "assets.h"
#include <stdlib.h>
#include <string.h>

static Session session;
static int fail(Tcl_Interp *ip, const char *why) {
    Tcl_SetObjResult(ip,Tcl_NewStringObj(why,-1));
    return TCL_ERROR;
}
static char *filename_utf8(Tcl_Obj *obj) {
    Tcl_DString bytes;
    Tcl_Encoding enc=Tcl_GetEncoding(NULL,"utf-8");
    Tcl_UtfToExternalDString(enc,Tcl_GetString(obj),-1,&bytes);
    char *result=strdup(Tcl_DStringValue(&bytes));
    Tcl_DStringFree(&bytes);
    Tcl_FreeEncoding(enc);
    return result;
}
static char *share_folder(Tcl_Interp *ip, Tcl_Obj *selection) {
    Tcl_Obj *absolute=Tcl_FSGetNormalizedPath(ip,selection);
    if (!absolute) return NULL;
    char *folder=filename_utf8(absolute);
    if (folder && !is_share_directory(folder)) { free(folder); return NULL; }
    return folder;
}
static int start(Tcl_Interp *ip, Tcl_Obj *mode, Tcl_Obj *address, Tcl_Obj *selection) {
    const char *host=Tcl_GetString(address);
    int count=0, allowed=!strcmp(host,"127.0.0.1");
    Tcl_Obj **entries;
    if (!allowed) {
        Tcl_Obj *list=interfaces();
        Tcl_IncrRefCount(list);
        Tcl_ListObjGetElements(ip,list,&count,&entries);
        for (int i=0;i<count;++i) if (!strcmp(host,Tcl_GetString(entries[i]))) allowed=1;
        Tcl_DecrRefCount(list);
    }
    if (!allowed) return fail(ip,"Choose an active private network interface.");
    if (session.http) return fail(ip,"End the current session first.");
    if (!strcmp(Tcl_GetString(mode),"shared")) {
        if (strcmp(host,"127.0.0.1")) return fail(ip,"The shared folder must use loopback.");
        session.destination=share_folder(ip,selection);
        if (!session.destination) return fail(ip,"Choose an existing shared folder.");
        session.shared=1;
    } else if (!strcmp(Tcl_GetString(mode),"receive")) {
        Tcl_StatBuf st;
        if (Tcl_FSStat(selection,&st) || !S_ISDIR(st.st_mode))
            return fail(ip,"Choose an existing destination folder.");
        session.destination=filename_utf8(selection);
        if (!session.destination) return fail(ip,"Out of memory.");
    } else if (!strcmp(Tcl_GetString(mode),"send")) {
        if (Tcl_ListObjGetElements(ip,selection,&count,&entries)!=TCL_OK) return TCL_ERROR;
        if (count<1 || count>FILE_LIMIT) return fail(ip,"Choose between 1 and 128 files.");
        for (int i=0;i<count;++i) {
            char *path=filename_utf8(entries[i]);
            SharedFile *f=&session.files[i];
            const char *base=path?strrchr(path,'/'):NULL;
            if (path) f->file=open_shared(path,&f->size);
            if (f->file) {
                ++session.count;
                f->name=strdup(base?base+1:path);
            }
            free(path);
            if (!f->file || !f->name || strlen(f->name)>1000) {
                session_stop(&session);
                return fail(ip,"A selected file could not be opened.");
            }
        }
    } else return fail(ip,"Unknown sharing mode.");
    if (!session_listen(&session,host)) {
        session_stop(&session);
        return fail(ip,"Could not start the local server on this address.");
    }
    Tcl_SetObjResult(ip,Tcl_ObjPrintf("http://%s:%d%s",host,session.port,session.prefix));
    return TCL_OK;
}
static int qr(Tcl_Interp *ip,const char *url) {
    uint8_t tmp[qrcodegen_BUFFER_LEN_FOR_VERSION(12)], code[sizeof(tmp)];
    if (!qrcodegen_encodeText(url,tmp,code,qrcodegen_Ecc_MEDIUM,1,12,qrcodegen_Mask_AUTO,true))
        return fail(ip,"Could not encode the session link.");
    int size=qrcodegen_getSize(code)+8;
    unsigned char ppm[32+73*73*3]; /* version 12 plus four quiet modules on each side */
    int pos=snprintf((char*)ppm,32,"P6\n%d %d\n255\n",size,size);
    for (int y=0;y<size;++y) for (int x=0;x<size;++x) {
        memset(ppm+pos,qrcodegen_getModule(code,x-4,y-4)?0:255,3);
        pos+=3;
    }
    Tcl_SetObjResult(ip,Tcl_NewByteArrayObj(ppm,pos));
    return TCL_OK;
}
static int native(ClientData data,Tcl_Interp *ip,int argc,Tcl_Obj *const argv[]) {
    (void)data;
    const char *cmd=argc>1?Tcl_GetString(argv[1]):"";
#ifdef _WIN32
    if (argc==3 && !strcmp(cmd,"drop")) {
        extern int install_drop(Tcl_Interp *,Tcl_Obj *);
        return install_drop(ip,argv[2]);
    }
#endif
    if (argc==5 && !strcmp(cmd,"start")) return start(ip,argv[2],argv[3],argv[4]);
    if (argc==3 && !strcmp(cmd,"qr")) return qr(ip,Tcl_GetString(argv[2]));
    if (argc==3 && !strcmp(cmd,"folder")) {
        if (!session.http || !session.shared) return fail(ip,"No shared-folder session is active.");
        char *folder=share_folder(ip,argv[2]);
        if (!folder) return fail(ip,"Choose an existing shared folder.");
        session_change_folder(&session,folder);
        return TCL_OK;
    }
    if (argc==2 && !strcmp(cmd,"logo"))
        Tcl_SetObjResult(ip,Tcl_NewStringObj(logo_b64,-1));
    else if (argc==2 && !strcmp(cmd,"interfaces")) Tcl_SetObjResult(ip,interfaces());
    else if (argc==2 && !strcmp(cmd,"stop")) session_stop(&session);
    else if (argc==2 && !strcmp(cmd,"status")) {
        if (session.http) {
            mg_lock_context(session.http);
            Tcl_DString label;
            Tcl_Encoding enc=Tcl_GetEncoding(NULL,"utf-8");
            Tcl_ExternalToUtfDString(enc,session.last,-1,&label);
            Tcl_SetObjResult(ip,Tcl_NewStringObj(Tcl_DStringValue(&label),-1));
            Tcl_DStringFree(&label);
            Tcl_FreeEncoding(enc);
            mg_unlock_context(session.http);
        }
    } else return fail(ip,"Invalid session operation.");
    return TCL_OK;
}
int main(int argc,char **argv) {
    (void)argc;
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *ip=Tcl_CreateInterp();
    mg_init_library(0);
    int rc=Tcl_Init(ip);
    Tcl_CreateObjCommand(ip,"native",native,NULL,NULL);
#ifdef QROPEN_TEST
    if (rc==TCL_OK && argc==2) rc=Tcl_EvalFile(ip,argv[1]);
#else
    if (rc==TCL_OK) rc=Tcl_Eval(ip,"package require Tk 8.6");
    if (rc==TCL_OK) rc=Tcl_Eval(ip,desktop_tcl);
    if (rc==TCL_OK) rc=Tcl_Eval(ip,"tkwait window .");
#endif
    if (rc!=TCL_OK) fprintf(stderr,"%s\n",Tcl_GetStringResult(ip));
    session_stop(&session);
    mg_exit_library();
    Tcl_DeleteInterp(ip);
    Tcl_Finalize();
    return rc==TCL_OK?0:1;
}
