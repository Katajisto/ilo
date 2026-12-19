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
    Ilo.draw_animation_frame("tiles.grass/r0", 0, .{1,0,0}, *camera);    
    Ilo.draw_animation_frame("tiles.model/r0", 0, .{0,0,1}, *camera);    
    Ilo.draw_animation_frame("tiles.model/r0", 0, .{0,0,0}, *camera);    
    Ilo.draw_animation_frame("tiles.model/r0", 0, .{0,0,2}, *camera);    
    Ilo.draw_animation_frame("tiles.model/r0", 0, .{0,0,3}, *camera);    
    Ilo.draw_animation_frame("tiles.model/r0", 0, .{0,0,4}, *camera);    
}
