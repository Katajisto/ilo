// We're rendering at a bit more than our final
// rendering resolution so we can do screenshake
// and also have shadows work better for offscreen
// objects that are slightly offscreen.
RENDER_WIDTH  : s32 = WIDTH  + 32;
RENDER_HEIGHT : s32 = HEIGHT + 32;


Buffers :: struct {
    depth    : Image; // just a u32 of the depth value
    normal   : Image;
    albedo   : Image;
    material : Image; // We'll store like emittance, reflectivity and maybe shininess
}

g_render_buffers : Buffers;

DEPTH_BIAS     : u32 : 0x8000_0000;
DEPTH_CLEAR    : u32 : 0;
NORMAL_CLEAR   : u32 : 0;
ALBEDO_CLEAR   : u32 : 0;
MATERIAL_CLEAR : u32 : 0;

init_buffers :: () {
    g_render_buffers.depth    = make_image(RENDER_WIDTH, RENDER_HEIGHT);
    g_render_buffers.normal   = make_image(RENDER_WIDTH, RENDER_HEIGHT);
    g_render_buffers.albedo   = make_image(RENDER_WIDTH, RENDER_HEIGHT);
    g_render_buffers.material = make_image(RENDER_WIDTH, RENDER_HEIGHT);
    clear_buffers();
}

clear_buffers :: () {
    fill(*g_render_buffers.depth,    DEPTH_CLEAR);
    fill(*g_render_buffers.normal,   NORMAL_CLEAR);
    fill(*g_render_buffers.albedo,   ALBEDO_CLEAR);
    fill(*g_render_buffers.material, MATERIAL_CLEAR);
}

// One pixel's values from every buffer.
Texel :: struct {
    depth    : u32;
    normal   : u32;
    albedo   : u32;
    material : u32;
}


render_buffers_to_screen :: () {
    using b := *g_render_buffers;
    // All buffers are RENDER_WIDTH x RENDER_HEIGHT, so one index reads the same pixel from each.
    margin_x := (RENDER_WIDTH  - screen.width)  / 2;
    margin_y := (RENDER_HEIGHT - screen.height) / 2;

    for y : 0..screen.height-1 {
        first := (y + margin_y) * RENDER_WIDTH + margin_x;
        row   := screen.pixels.data + y * screen.width;
        for x : 0..screen.width-1 {
            i := first + x;
            t := Texel.{
                depth    = depth.pixels.data[i],
                normal   = normal.pixels.data[i],
                albedo   = albedo.pixels.data[i],
                material = material.pixels.data[i],
            };
            color, visible := inline shade(t);
            if visible  row[x] = color;
        }
    }
}
