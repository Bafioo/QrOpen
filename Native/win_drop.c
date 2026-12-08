#ifdef _WIN32
#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <tcl.h>
#include <stdint.h>
#include <stdlib.h>

static LRESULT CALLBACK dropped(HWND window, UINT msg, WPARAM w, LPARAM l,
                                UINT_PTR id, DWORD_PTR data) {
    if (msg == WM_NCDESTROY) RemoveWindowSubclass(window, dropped, id);
    if (msg != WM_DROPFILES) return DefSubclassProc(window, msg, w, l);
    HDROP drop = (HDROP)w;
    UINT count = DragQueryFileW(drop, 0xffffffff, NULL, 0);
    Tcl_Interp *ip = (Tcl_Interp *)data;
    Tcl_Obj *paths = Tcl_NewListObj(0, NULL);
    Tcl_IncrRefCount(paths);
    for (UINT i = 0; i < count && i < 129; ++i) {
        UINT len = DragQueryFileW(drop, i, NULL, 0);
        wchar_t *path = calloc(len + 1, sizeof(*path));
        if (!path) break;
        if (DragQueryFileW(drop, i, path, len + 1)) {
            for (UINT j = 0; j < len; ++j) if (path[j] == L'\\') path[j] = L'/';
            Tcl_ListObjAppendElement(ip, paths, Tcl_NewUnicodeObj((Tcl_UniChar*)path, len));
        }
        free(path);
    }
    DragFinish(drop);
    Tcl_Obj *args[] = {Tcl_NewStringObj("begin",-1), Tcl_NewStringObj("send",-1), paths};
    Tcl_IncrRefCount(args[0]); Tcl_IncrRefCount(args[1]);
    if (Tcl_EvalObjv(ip,3,args,TCL_EVAL_GLOBAL)!=TCL_OK) Tcl_BackgroundException(ip,TCL_ERROR);
    for (unsigned i=0;i<3;++i) Tcl_DecrRefCount(args[i]);
    return 0;
}
int install_drop(Tcl_Interp *ip,Tcl_Obj *frame) {
    Tcl_WideInt address;
    if (Tcl_GetWideIntFromObj(ip,frame,&address)!=TCL_OK) return TCL_ERROR;
    HWND window=(HWND)(uintptr_t)address;
    if (!SetWindowSubclass(window,dropped,1,(DWORD_PTR)ip)) return TCL_ERROR;
    DragAcceptFiles(window,TRUE);
    return TCL_OK;
}
#endif
