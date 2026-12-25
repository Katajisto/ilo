#scope_export

clear :: (color : u32) {
    fill(*screen, color);
    clear_buffers();
}

fill_rect :: (x : s32, y : s32, width : s32, height : s32, color : u32) {
    x0 := max(x, 0);
    y0 := max(y, 0);
    x1 := min(x + width,  screen.width);
    y1 := min(y + height, screen.height);

    for py : y0..y1-1 {
        row := screen.pixels.data + py * screen.width;
        for px : x0..x1-1  row[px] = color;
    }
}

#scope_file

#import "Basic";
