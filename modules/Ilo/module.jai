Qoa :: #import,file "modules/Qoa.jai";
Qoi :: #import,file "modules/Qoi.jai";

#load "image.jai";
#load "draw.jai";
#load "backend/api.jai";

#if OS == .WASM {
    #load "backend/wasm/index.jai";
} else {
    #load "backend/jailibs/index.jai";
}
