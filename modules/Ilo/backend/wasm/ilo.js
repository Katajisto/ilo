let memory;
let exports;

// Each #foreign procedure of the Jai program needs a function here.
const imports_for_jai = {
    wasm_write_string: (s_count, s_data, to_standard_error) => {
        write_to_console_log(js_string_from_jai_string(s_data, s_count), to_standard_error);
    },

    wasm_debug_break: () => {
        debugger;
    },

    // LLVM calls this for the memcmp intrinsic, for example in string compares.
    memcmp: (a, b, count) => {
        const bytes = new Uint8Array(memory.buffer);
        const pa = Number(a), pb = Number(b), n = Number(count);
        for (let i = 0; i < n; i++) {
            if (bytes[pa + i] != bytes[pb + i]) return bytes[pa + i] - bytes[pb + i];
        }
        return 0;
    },

    ilo_wasm_start: (title_count, title_data) => {
        document.title = js_string_from_jai_string(title_data, title_count);

        source    = document.createElement("canvas");
        source_2d = source.getContext("2d");
        canvas    = document.createElement("canvas");
        canvas_2d = canvas.getContext("2d");
        document.body.appendChild(canvas);
        listen_for_input();

        const frame = (timestamp) => {
            exports.ilo_wasm_frame(timestamp);
            requestAnimationFrame(frame);
        };
        requestAnimationFrame(frame);
    },

    ilo_wasm_pack_size: () => {
        return BigInt(pack.byteLength);
    },

    ilo_wasm_pack_copy: (destination) => {
        new Uint8Array(memory.buffer, Number(destination), pack.byteLength).set(pack);
        pack = new Uint8Array(0);
    },

    ilo_wasm_present: (pixels, width, height) => {
        if (source.width != width || source.height != height) {
            source.width  = width;
            source.height = height;
            resize_canvas();
        }

        // Not the resize event: it can fire before innerWidth changes, and a dpr change can fire none.
        if (window.innerWidth != sized_for.width || window.innerHeight != sized_for.height || window.devicePixelRatio != sized_for.dpr) {
            resize_canvas();
        }

        // Make the view each frame: the buffer changes if the memory grows.
        const bytes = new Uint8ClampedArray(memory.buffer, Number(pixels), width * height * 4);
        source_2d.putImageData(new ImageData(bytes, width, height), 0, 0);

        canvas_2d.imageSmoothingEnabled = false;
        canvas_2d.drawImage(source, 0, 0, canvas.width, canvas.height);
    },

    ilo_wasm_sound_frames_wanted: () => {
        if (!audio || audio.state != "running") return 0;
        const queued_seconds = Math.max(0, sound_end_time - audio.currentTime);
        return Math.ceil((SOUND_BUFFERED_SECONDS - queued_seconds) * SOUND_RATE);
    },

    ilo_wasm_sound_play: (samples, frames) => {
        const input  = new Int16Array(memory.buffer, Number(samples), frames * 2);
        const buffer = audio.createBuffer(2, frames, SOUND_RATE);
        const left   = buffer.getChannelData(0);
        const right  = buffer.getChannelData(1);
        for (let i = 0; i < frames; i++) {
            left[i]  = input[i * 2]     / 32768;
            right[i] = input[i * 2 + 1] / 32768;
        }

        const node = audio.createBufferSource();
        node.buffer = buffer;
        node.connect(audio.destination);

        const start_time = Math.max(sound_end_time, audio.currentTime);
        node.start(start_time);
        sound_end_time = start_time + frames / SOUND_RATE;
    },
};

const SOUND_RATE             = 44100; // The same as in api.jai.
const SOUND_BUFFERED_SECONDS = 0.05;
let audio;
let sound_end_time = 0;

// The browser permits sound only after a click or a key press.
function unlock_sound() {
    if (!audio) audio = new AudioContext({ sampleRate: SOUND_RATE });
    if (audio.state != "running") audio.resume();
}

// KeyboardEvent.code to the Key enum in api.jai.
const KEYS = {
    Backspace: 8, Tab: 9, Enter: 13, Space: 32,
    ArrowUp: 128, ArrowDown: 129, ArrowLeft: 130, ArrowRight: 131,
    ShiftLeft: 132, ShiftRight: 132, ControlLeft: 133, ControlRight: 133, AltLeft: 134, AltRight: 134,
    F1: 138, F2: 139, F3: 140, F4: 141,
};
for (const c of "ABCDEFGHIJKLMNOPQRSTUVWXYZ") KEYS["Key"   + c] = c.charCodeAt(0);
for (const c of "0123456789")                 KEYS["Digit" + c] = c.charCodeAt(0);

const MOUSE_BUTTONS = [135, 136, 137];

function listen_for_input() {
    window.addEventListener("keydown", (event) => {
        unlock_sound();
        const key = KEYS[event.code];
        if (!key || event.metaKey) return;
        if (!event.ctrlKey) event.preventDefault();
        exports.ilo_wasm_key(key, 1);
    });
    window.addEventListener("keyup", (event) => {
        const key = KEYS[event.code];
        if (key) exports.ilo_wasm_key(key, 0);
    });

    const move = (event) => {
        const rect = canvas.getBoundingClientRect();
        exports.ilo_wasm_mouse(Math.floor((event.clientX - rect.left) * source.width  / rect.width),
                               Math.floor((event.clientY - rect.top)  * source.height / rect.height));
    };
    const button = (event, down) => {
        move(event);
        const key = MOUSE_BUTTONS[event.button];
        if (key) exports.ilo_wasm_key(key, down);
    };
    window.addEventListener("mousemove", move);
    window.addEventListener("mousedown", (event) => { unlock_sound(); button(event, 1); });
    window.addEventListener("mouseup",   (event) => button(event, 0));

    window.addEventListener("contextmenu", (event) => event.preventDefault());
    window.addEventListener("blur", () => exports.ilo_wasm_release_all_keys());
}

let source;     // The screen at 1x, not in the page.
let source_2d;
let canvas;     // The screen at the integer prescale; the browser scales it the rest of the way.
let canvas_2d;
const sized_for = { width: 0, height: 0, dpr: 0 };

// Sharp bilinear, in device pixels: integer prescale with nearest, then the rest with linear.
function resize_canvas() {
    if (!source.width) return;
    const dpr = window.devicePixelRatio;
    sized_for.width  = window.innerWidth;
    sized_for.height = window.innerHeight;
    sized_for.dpr    = dpr;
    const window_width  = window.innerWidth  * dpr;
    const window_height = window.innerHeight * dpr;

    let   fit = Math.min(window_width / source.width, window_height / source.height);
    const n   = Math.max(1, Math.floor(fit));
    if (fit >= n && fit < n * 1.01) fit = n; // Snap: a linear step this small only blurs.
    canvas.width  = source.width  * n;
    canvas.height = source.height * n;

    const width  = Math.round(source.width  * fit);
    const height = Math.round(source.height * fit);
    canvas.style.width  = (width  / dpr) + "px";
    canvas.style.height = (height / dpr) + "px";
    canvas.style.left   = (Math.floor((window_width  - width)  / 2) / dpr) + "px";
    canvas.style.top    = (Math.floor((window_height - height) / 2) / dpr) + "px";
}

const imports = {
    env: new Proxy(imports_for_jai, {
        get(target, prop) {
            if (target.hasOwnProperty(prop)) return target[prop];
            return () => { throw new Error("Missing function: " + prop); };
        },
    }),
};

let pack = new Uint8Array(0);

const pack_fetch = fetch("data.pack")
    .then((response) => {
        if (!response.ok) throw new Error("HTTP " + response.status);
        return response.arrayBuffer();
    })
    .then((buffer) => { pack = new Uint8Array(buffer); })
    .catch((error) => { console.error("Ilo: cannot fetch data.pack: " + error.message); });

Promise.all([WebAssembly.instantiateStreaming(fetch("main.wasm"), imports), pack_fetch]).then(([obj]) => {
    exports = obj.instance.exports;
    memory  = exports.memory;
    exports.main(0, BigInt(0));
});

const text_decoder = new TextDecoder();
function js_string_from_jai_string(pointer, length) {
    const u8 = new Uint8Array(memory.buffer);
    return text_decoder.decode(u8.subarray(Number(pointer), Number(pointer) + Number(length)));
}

// console.log adds a newline on each call, so keep text until a newline.
let console_buffer = "";
let console_buffer_is_standard_error;
let console_timeout;
const FLUSH_CONSOLE_AFTER_MS = 3;

function write_to_console_log(str, to_standard_error) {
    if (console_buffer && console_buffer_is_standard_error != to_standard_error) {
        flush_buffer();
    }

    console_buffer_is_standard_error = to_standard_error;
    const lines = str.split("\n");
    for (let i = 0; i < lines.length - 1; i++) {
        console_buffer += lines[i];
        flush_buffer();
    }

    console_buffer += lines[lines.length - 1];

    clearTimeout(console_timeout);
    if (console_buffer) {
        console_timeout = setTimeout(flush_buffer, FLUSH_CONSOLE_AFTER_MS);
    }
}

function flush_buffer() {
    if (!console_buffer) return;
    if (console_buffer_is_standard_error) console.error(console_buffer);
    else                                  console.log(console_buffer);
    console_buffer = "";
}
