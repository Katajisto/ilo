#import "Basic";
#import "Math";

Ilo :: #import "Ilo";

main :: () {
    print("Hello sailor!\n");
    Ilo.run("Gam!", update, draw);
}

SQUARE_SIZE          :: 16;
SQUARE_PIXELS_PER_S  :: 120.0;
square_x : float;

update :: () {
}

draw :: () {
}
