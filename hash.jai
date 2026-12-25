#scope_module

// FNV-1a. For telling whether the bytes of a pack entry changed, not for anything that needs to resist an attacker.
FNV_SEED : u64 : 14695981039346656037;

hash_bytes :: (data : [] u8, seed : u64 = FNV_SEED) -> u64 {
    hash := seed;
    for data {
        hash ^= it;
        hash *= 1099511628211;
    }
    return hash;
}
