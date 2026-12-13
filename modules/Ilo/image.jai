#scope_export

// Pixels: R, G, B, A bytes, premultiplied (0xAABBGGRR as u32), rows from the top.
Image :: struct {
    width  : s32;
    height : s32;
    pixels : [] u32;
}

make_image :: (width : s32, height : s32) -> Image {
    image : Image;
    image.width  = width;
    image.height = height;
    image.pixels = NewArray(width * height, u32);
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

color_from_hex_rrggbbaa :: (hex : u32) -> u32 {
    r := cast(u8) ((hex >> 24) & 0xFF);
    g := cast(u8) ((hex >> 16) & 0xFF);
    b := cast(u8) ((hex >>  8) & 0xFF);
    a := cast(u8) ( hex        & 0xFF);
    return rgba8_premultiplied(r, g, b, a);
}

fill :: (image : *Image, color : u32) {
    for * image.pixels  it.* = color;
}

#scope_file

#import "Basic";
