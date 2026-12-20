#import "Basic";
#import "Math";

Ilo :: #import "Ilo"(DEBUG_BUILD = DEBUG_BUILD);

initted : bool = false;

main :: () {
    print("Hello sailor!\n");
    Ilo.run("Gam!", update, draw);
}

camera : Ilo.Camera;

update :: () {
}

draw :: () {
    Ilo.clear(Ilo.color_rgb(0x000000));

    grass := Ilo.get_animation_handle("tiles.grass/r0");
    if !grass.valid return;
    
    for x: 0..1000 {
        for y : 0..1000 {
            Ilo.draw_animation_frame(grass, 0, .{cast(float)x,cast(float)y,0}, *camera);    
        }
    }
}
