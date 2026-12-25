#scope_export

Pixel_Format :: enum {
    RGBA8_PREMULTIPLIED; // 0xAABBGGRR
    RGBA8_RAW;           // 0xAABBGGRR
    DEPTH;               // Depth values as U32
}

Image :: struct {
    width  : s32;
    height : s32;
    pixels : [] u32;
    valid  : bool = false;
    format : Pixel_Format = .RGBA8_PREMULTIPLIED;
}

make_image :: (width : s32, height : s32) -> Image {
    image : Image;
    image.width  = width;
    image.height = height;
    image.pixels = NewArray(width * height, u32);
    image.valid = true;
    return image;
}

rgba8_premultiplied :: (r : u8, g : u8, b : u8, a : u8) -> u32 {
    // Widen first: a u8 shifted by 24 is 0.
    r32, g32, b32, a32 : u32 = r, g, b, a;
    pr := (r32 * a32 + 127) / 255;
    pg := (g32 * a32 + 127) / 255;
    pb := (b32 * a32 + 127) / 255;
    return pr | (pg << 8) | (pb << 16) | (a32 << 24);
}

color_rgba :: (hex : u32) -> u32 {
    r := cast(u8) ((hex >> 24) & 0xFF);
    g := cast(u8) ((hex >> 16) & 0xFF);
    b := cast(u8) ((hex >>  8) & 0xFF);
    a := cast(u8) ( hex        & 0xFF);
    return rgba8_premultiplied(r, g, b, a);
}

color_rgb :: (hex : u32) -> u32 {
    r := cast(u8) ((hex >> 16) & 0xFF);
    g := cast(u8) ((hex >>  8) & 0xFF);
    b := cast(u8) ( hex        & 0xFF);
    return rgba8_premultiplied(r, g, b, 255);
}

to_rgba :: (pixel : u32) -> (r : u8, g : u8, b : u8, a : u8) {
    a := pixel >> 24;
    if a == 0  return 0, 0, 0, 0;

    r := ((pixel       & 0xFF) * 255 + a / 2) / a;
    g := ((pixel >>  8 & 0xFF) * 255 + a / 2) / a;
    b := ((pixel >> 16 & 0xFF) * 255 + a / 2) / a;
    return cast(u8) r, cast(u8) g, cast(u8) b, cast(u8) a;
}

fill :: (image : *Image, color : u32) {
    for * image.pixels  it.* = color;
}

#scope_file

#import "Basic";
