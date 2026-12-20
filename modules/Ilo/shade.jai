shade :: (t : Texel) -> color : u32, visible : bool {
    #if DEBUG_BUILD {
        if g_debug_state.rendering_layer == {
            case .DEFAULT;
                return pixel_shader(t), true;
            case .NORMALS;
                return t.normal, true;
            case .ALBEDO;
                return t.albedo, true;
            case .DEPTH;
                return t.depth, true;
        }
    } else {
        return pixel_shader(t), true;
    }
}

to_rgba_vector :: (color: u32) -> Vector4 {
    r, g, b, a := to_rgba(color);
    return Vector4.{r / 255.0, g / 255.0, b / 255.0, a / 255.0};
}

vector_to_rgba :: (color : Vector3) -> u32 {
    to_u8 :: (c : float) -> u8 { return cast(u8) (clamp(c, 0, 1) * 255 + 0.5); }
    return rgba8_premultiplied(to_u8(color.x), to_u8(color.y), to_u8(color.z), 255);
}

pixel_shader :: (t : Texel) -> color : u32 {
    return t.albedo;
    albedo := to_rgba_vector(t.albedo);
    normal := to_rgba_vector(t.normal).xyz * 2 - Vector3.{1,1,1};
    
    angle := cast(float)time;
    L := normalize(Vector3.{cos(angle), sin(angle), 0.5}); 
    
    NdotL := dot(normal, L);

    final := albedo.xyz * NdotL;
    return vector_to_rgba(final);    
}
