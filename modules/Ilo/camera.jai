Camera :: struct {
    center        : Vector3;    
    target_center : Vector3;
    speed         : float;
    max_slack     : float;
};

TILE_HALF_WIDTH  :: 16.0;
TILE_HALF_HEIGHT :: 8.0;
TILE_Z_HEIGHT    :: 16.0;

world_to_screen :: (camera : *Camera, position : Vector3) -> (s32, s32) {
    relative := position - camera.center;
    x := (relative.x - relative.y) * TILE_HALF_WIDTH + WIDTH / 2.0;
    y := (relative.x + relative.y) * TILE_HALF_HEIGHT - relative.z * TILE_Z_HEIGHT + HEIGHT / 2.0;
    return cast(s32) floor(x), cast(s32) floor(y);
}



world_to_depth_offset :: (position : Vector3) -> s32 {
    return cast(s32) floor((position.x + position.y + position.z) * 8 * 64);
}

#scope_file

#import "Math";
