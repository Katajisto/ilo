// Port of qoa.h: Copyright (c) 2023, Dominic Szablewski - https://phoboslab.org
// SPDX-License-Identifier: MIT

QOA_MIN_FILESIZE     :: 16;
QOA_MAX_CHANNELS     :: 8;
QOA_SLICE_LEN        :: 20;
QOA_SLICES_PER_FRAME :: 256;
QOA_FRAME_LEN        :: QOA_SLICES_PER_FRAME * QOA_SLICE_LEN;
QOA_LMS_LEN          :: 4;

Qoa_Lms :: struct {
    history : [QOA_LMS_LEN] s32;
    weights : [QOA_LMS_LEN] s32;
}

Qoa_Desc :: struct {
    channels   : u32;
    samplerate : u32;
    samples    : u32; // Per channel.
    lms        : [QOA_MAX_CHANNELS] Qoa_Lms;
}

// All sample data is interleaved.

qoa_encode :: (sample_data : [] s16, channels : u32, samplerate : u32) -> ok : bool, encoded : [] u8 {
    if channels == 0 || channels > QOA_MAX_CHANNELS        return false, .[];
    if samplerate == 0 || samplerate > 0xff_ffff           return false, .[];
    if !sample_data.count || sample_data.count % channels  return false, .[];
    if sample_data.count / channels > 0xffff_ffff          return false, .[];

    qoa : Qoa_Desc;
    qoa.channels   = channels;
    qoa.samplerate = samplerate;
    qoa.samples    = xx (sample_data.count / channels);
    qoa_init_lms(*qoa);

    samples    : s64 = qoa.samples;
    num_frames := (samples + QOA_FRAME_LEN - 1) / QOA_FRAME_LEN;
    num_slices := (samples + QOA_SLICE_LEN - 1) / QOA_SLICE_LEN;
    encoded := NewArray(8 + num_frames * (8 + QOA_LMS_LEN * 4 * channels) + num_slices * 8 * channels, u8, initialized = false);

    p := qoa_encode_header(*qoa, encoded.data);
    sample_index := 0;
    while sample_index < samples {
        frame_len := min(QOA_FRAME_LEN, samples - sample_index);
        p += qoa_encode_frame(sample_data.data + sample_index * channels, *qoa, frame_len, encoded.data + p);
        sample_index += frame_len;
    }

    assert(p == encoded.count);
    return true, encoded;
}

qoa_decode :: (bytes : [] u8) -> ok : bool, sample_data : [] s16, qoa : Qoa_Desc {
    qoa : Qoa_Desc;
    p := qoa_decode_header(bytes, *qoa);
    if !p  return false, .[], qoa;

    num_frames    := (cast(s64) qoa.samples + QOA_FRAME_LEN - 1) / QOA_FRAME_LEN;
    total_samples := num_frames * QOA_FRAME_LEN * qoa.channels;
    if total_samples > 0x7fff_ffff  return false, .[], qoa;

    sample_data := NewArray(total_samples, s16, initialized = false);
    if !sample_data.data  return false, .[], qoa;

    sample_index := 0;
    while sample_index < qoa.samples {
        frame_size, frame_len := qoa_decode_frame(array_view(bytes, p), *qoa, sample_data.data + sample_index * qoa.channels);
        p            += frame_size;
        sample_index += frame_len;
        if frame_len != QOA_FRAME_LEN  break;
    }

    if !sample_index {
        array_free(sample_data);
        return false, .[], qoa;
    }

    // Less than the header says if the file is cut.
    qoa.samples       = xx sample_index;
    sample_data.count = sample_index * qoa.channels;
    return true, sample_data, qoa;
}

qoa_init_lms :: (qoa : *Qoa_Desc) {
    for * qoa.lms {
        it.history = .[0, 0, 0, 0];
        it.weights = .[0, 0, -(1 << 13), 1 << 14];
    }
}

qoa_max_frame_size :: (qoa : *Qoa_Desc) -> s64 {
    return 8 + QOA_LMS_LEN * 4 * cast(s64) qoa.channels + 8 * QOA_SLICES_PER_FRAME * cast(s64) qoa.channels;
}

qoa_encode_header :: (qoa : *Qoa_Desc, bytes : *u8) -> bytes_written : s64 {
    p := 0;
    write_u64((cast(u64) QOA_MAGIC << 32) | qoa.samples, bytes, *p);
    return p;
}

// Call qoa_init_lms before the first frame.
qoa_encode_frame :: (sample_data : *s16, qoa : *Qoa_Desc, frame_len : s64, bytes : *u8) -> bytes_written : s64 {
    channels : s64 = qoa.channels;

    slices     := (frame_len + QOA_SLICE_LEN - 1) / QOA_SLICE_LEN;
    frame_size := 8 + QOA_LMS_LEN * 4 * channels + 8 * slices * channels;
    prev_scalefactor : [QOA_MAX_CHANNELS] s64;

    p := 0;
    write_u64(((cast(u64) qoa.channels)   << 56) |
              ((cast(u64) qoa.samplerate) << 32) |
              ((cast(u64) frame_len)      << 16) |
                cast(u64) frame_size, bytes, *p);

    for c : 0..channels - 1 {
        history, weights : u64;
        for i : 0..QOA_LMS_LEN - 1 {
            history = (history << 16) | cast(u64) (qoa.lms[c].history[i] & 0xffff);
            weights = (weights << 16) | cast(u64) (qoa.lms[c].weights[i] & 0xffff);
        }
        write_u64(history, bytes, *p);
        write_u64(weights, bytes, *p);
    }

    sample_index := 0;
    while sample_index < frame_len {
        slice_len := min(QOA_SLICE_LEN, frame_len - sample_index);

        for c : 0..channels - 1 {
            slice_start := sample_data + sample_index * channels + c;

            best_rank        : u64 = 0xffff_ffff_ffff_ffff;
            best_slice       : u64;
            best_lms         : Qoa_Lms;
            best_scalefactor : s64;

            for sfi : 0..15 {
                scalefactor := (sfi + prev_scalefactor[c]) & 15;

                lms          := qoa.lms[c];
                slice        := cast(u64) scalefactor;
                current_rank : u64;

                for si : 0..slice_len - 1 {
                    sample    := cast(s32) slice_start[si * channels];
                    predicted := lms_predict(*lms);

                    scaled        := div_away_from_zero(sample - predicted, scalefactor);
                    quantized     := QUANT_TAB[clamp(scaled, -8, 8) + 8];
                    dequantized   := DEQUANT_TAB[scalefactor][quantized];
                    reconstructed := clamp(predicted + dequantized, -32768, 32767);

                    // Large weights cause pops and clicks.
                    weights_squared := lms.weights[0] * lms.weights[0] +
                                       lms.weights[1] * lms.weights[1] +
                                       lms.weights[2] * lms.weights[2] +
                                       lms.weights[3] * lms.weights[3];
                    weights_penalty := cast(s64) max((weights_squared >> 18) - 0x8ff, 0);

                    error := cast(s64) (sample - reconstructed);
                    current_rank += cast(u64) (error * error + weights_penalty * weights_penalty);
                    if current_rank > best_rank  break;

                    lms_update(*lms, reconstructed, dequantized);
                    slice = (slice << 3) | cast(u64) quantized;
                }

                if current_rank < best_rank {
                    best_rank        = current_rank;
                    best_slice       = slice;
                    best_lms         = lms;
                    best_scalefactor = scalefactor;
                }
            }

            prev_scalefactor[c] = best_scalefactor;
            qoa.lms[c]          = best_lms;

            best_slice <<= (QOA_SLICE_LEN - slice_len) * 3;
            write_u64(best_slice, bytes, *p);
        }

        sample_index += QOA_SLICE_LEN;
    }

    return p;
}

// Returns the offset of the first frame, or 0 if the header is not valid.
qoa_decode_header :: (bytes : [] u8, qoa : *Qoa_Desc) -> bytes_read : s64 {
    if bytes.count < QOA_MIN_FILESIZE  return 0;

    p := 0;
    file_header := read_u64(bytes.data, *p);
    if (file_header >> 32) != QOA_MAGIC  return 0;

    frame_header := read_u64(bytes.data, *p);
    qoa.samples    = cast(u32) (file_header & 0xffff_ffff);
    qoa.channels   = cast(u32) (frame_header >> 56);
    qoa.samplerate = cast(u32) ((frame_header >> 32) & 0xff_ffff);

    if qoa.samples == 0 || qoa.samplerate == 0                   return 0;
    if qoa.channels == 0 || qoa.channels > QOA_MAX_CHANNELS  return 0;
    return 8;
}

// sample_data must have room for QOA_FRAME_LEN * channels. Returns 0, 0 if the frame is not valid.
qoa_decode_frame :: (bytes : [] u8, qoa : *Qoa_Desc, sample_data : *s16) -> bytes_read : s64, frame_len : s64 {
    if bytes.count < 8 + QOA_LMS_LEN * 4 * qoa.channels  return 0, 0;

    p := 0;
    frame_header := read_u64(bytes.data, *p);
    channels   := cast(s64)  (frame_header >> 56);
    samplerate := cast(s64) ((frame_header >> 32) & 0xff_ffff);
    samples    := cast(s64) ((frame_header >> 16) & 0xffff);
    frame_size := cast(s64)  (frame_header        & 0xffff);

    header_size := 8 + QOA_LMS_LEN * 4 * channels;
    num_slices  := (samples + QOA_SLICE_LEN - 1) / QOA_SLICE_LEN;

    if channels != qoa.channels || samplerate != qoa.samplerate  return 0, 0;
    if frame_size < header_size || frame_size > bytes.count      return 0, 0;
    if num_slices > QOA_SLICES_PER_FRAME                         return 0, 0;
    if num_slices * channels > (frame_size - header_size) / 8    return 0, 0;

    for c : 0..channels - 1 {
        history := read_u64(bytes.data, *p);
        weights := read_u64(bytes.data, *p);
        for i : 0..QOA_LMS_LEN - 1 {
            qoa.lms[c].history[i] = cast,trunc(s16) (history >> 48);
            qoa.lms[c].weights[i] = cast,trunc(s16) (weights >> 48);
            history <<= 16;
            weights <<= 16;
        }
    }

    sample_index := 0;
    while sample_index < samples {
        slice_len := min(QOA_SLICE_LEN, samples - sample_index);

        for c : 0..channels - 1 {
            lms   := *qoa.lms[c];
            out   := sample_data + sample_index * channels + c;
            slice := read_u64(bytes.data, *p);

            scalefactor := slice >> 60;
            slice <<= 4;

            for si : 0..slice_len - 1 {
                dequantized   := DEQUANT_TAB[scalefactor][slice >> 61];
                reconstructed := clamp(lms_predict(lms) + dequantized, -32768, 32767);

                out[si * channels] = cast(s16) reconstructed;
                slice <<= 3;

                lms_update(lms, reconstructed, dequantized);
            }
        }

        sample_index += QOA_SLICE_LEN;
    }

    return p, samples;
}

#if OS != .WASM {
    qoa_write :: (path : string, sample_data : [] s16, channels : u32, samplerate : u32) -> ok : bool {
        ok, encoded := qoa_encode(sample_data, channels, samplerate);
        if !ok  return false;
        defer array_free(encoded);
        return write_entire_file(path, encoded.data, encoded.count);
    }

    qoa_read :: (path : string) -> ok : bool, sample_data : [] s16, qoa : Qoa_Desc {
        file, read_ok := read_entire_file(path);
        if !read_ok  return false, .[], .{};
        defer free(file);
        ok, sample_data, qoa := qoa_decode(cast([] u8) file);
        return ok, sample_data, qoa;
    }
}

#scope_file

#import "Basic";
#import "Math";

#if OS != .WASM {
    #import "File";
}

QOA_MAGIC :: 0x716f6166; // "qoaf"

QUANT_TAB :: s32.[
    7, 7, 7, 5, 5, 3, 3, 1, // -8..-1
    0,                      //  0
    0, 2, 2, 4, 4, 6, 6, 6, //  1..8
];

// ((1 << 16) + scalefactor - 1) / scalefactor
RECIPROCAL_TAB :: s32.[
    65536, 9363, 3121, 1457, 781, 475, 311, 216, 156, 117, 90, 71, 57, 47, 39, 32,
];

DEQUANT_TAB :: [8] s32.[
    .[   1,    -1,    3,    -3,    5,    -5,     7,     -7],
    .[   5,    -5,   18,   -18,   32,   -32,    49,    -49],
    .[  16,   -16,   53,   -53,   95,   -95,   147,   -147],
    .[  34,   -34,  113,  -113,  203,  -203,   315,   -315],
    .[  63,   -63,  210,  -210,  378,  -378,   588,   -588],
    .[ 104,  -104,  345,  -345,  621,  -621,   966,   -966],
    .[ 158,  -158,  528,  -528,  950,  -950,  1477,  -1477],
    .[ 228,  -228,  760,  -760, 1368, -1368,  2128,  -2128],
    .[ 316,  -316, 1053, -1053, 1895, -1895,  2947,  -2947],
    .[ 422,  -422, 1405, -1405, 2529, -2529,  3934,  -3934],
    .[ 548,  -548, 1828, -1828, 3290, -3290,  5117,  -5117],
    .[ 696,  -696, 2320, -2320, 4176, -4176,  6496,  -6496],
    .[ 868,  -868, 2893, -2893, 5207, -5207,  8099,  -8099],
    .[1064, -1064, 3548, -3548, 6386, -6386,  9933,  -9933],
    .[1286, -1286, 4288, -4288, 7718, -7718, 12005, -12005],
    .[1536, -1536, 5120, -5120, 9216, -9216, 14336, -14336],
];

lms_predict :: inline (lms : *Qoa_Lms) -> s32 {
    prediction : s32;
    for i : 0..QOA_LMS_LEN - 1  prediction += lms.weights[i] * lms.history[i];
    return prediction >> 13;
}

lms_update :: inline (lms : *Qoa_Lms, sample : s32, residual : s32) {
    delta := residual >> 4;
    for i : 0..QOA_LMS_LEN - 1  lms.weights[i] += ifx lms.history[i] < 0 then -delta else delta;
    for i : 0..QOA_LMS_LEN - 2  lms.history[i] = lms.history[i + 1];
    lms.history[QOA_LMS_LEN - 1] = sample;
}

div_away_from_zero :: inline (v : s32, scalefactor : s64) -> s32 {
    n := (v * RECIPROCAL_TAB[scalefactor] + (1 << 15)) >> 16;
    return n + sign_of(v) - sign_of(n);
}

sign_of :: inline (v : s32) -> s32 {
    return cast(s32) (v > 0) - cast(s32) (v < 0);
}

read_u64 :: inline (bytes : *u8, p : *s64) -> u64 {
    result : u64;
    for 0..7  result = (result << 8) | bytes[p.* + it];
    p.* += 8;
    return result;
}

write_u64 :: inline (v : u64, bytes : *u8, p : *s64) {
    for 0..7  bytes[p.* + it] = cast(u8) ((v >> (56 - it * 8)) & 0xff);
    p.* += 8;
}
