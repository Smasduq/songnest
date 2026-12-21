//! JNI entry point for embedding `songnest-server` (with the Chaquopy
//! `songnestpy` extractor) inside the Flutter Android process.
//!
//! `MainActivity.onCreate` starts Chaquopy first, then calls
//! `NativeBackend.startServer(context, dataDir, port)` once. This initializes
//! `ndk-context` (required by `crates/extract/src/songnestpy.rs`) and spawns
//! the Axum HTTP server on `127.0.0.1:<port>` in a background Tokio runtime.

#[cfg(target_os = "android")]
mod android {
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Once;

    use jni::objects::{JClass, JObject, JString};
    use jni::sys::{jboolean, jint, JNI_FALSE, JNI_TRUE};
    use jni::JNIEnv;

    static NDK_INIT: Once = Once::new();
    static SERVER_STARTED: AtomicBool = AtomicBool::new(false);

    /// Called from Kotlin `com.songnest.app.NativeBackend.startServer`.
    #[no_mangle]
    pub extern "system" fn Java_com_songnest_app_NativeBackend_startServer(
        mut env: JNIEnv,
        _class: JClass,
        context: JObject,
        data_dir: JString,
        port: jint,
    ) -> jboolean {
        let dir: String = match env.get_string(&data_dir) {
            Ok(s) => s.into(),
            Err(e) => {
                eprintln!("songnest-android-ffi: invalid data_dir: {e}");
                return JNI_FALSE;
            }
        };

        let vm = match env.get_java_vm() {
            Ok(vm) => vm,
            Err(e) => {
                eprintln!("songnest-android-ffi: get_java_vm failed: {e}");
                return JNI_FALSE;
            }
        };

        let global_ctx = match env.new_global_ref(&context) {
            Ok(r) => r,
            Err(e) => {
                eprintln!("songnest-android-ffi: new_global_ref failed: {e}");
                return JNI_FALSE;
            }
        };

        // Initialize ndk-context once with a process-lifetime global Context ref
        // so `songnestpy.rs` can resolve `com.chaquo.python.Python` via ClassLoader.
        let mut init_ok = true;
        NDK_INIT.call_once(|| {
            let vm_ptr = vm.get_java_vm_pointer().cast::<c_void>();
            let ctx_ptr = global_ctx.as_raw().cast::<c_void>();
            if vm_ptr.is_null() || ctx_ptr.is_null() {
                init_ok = false;
                return;
            }
            // SAFETY: Both pointers remain valid for the process lifetime because
            // `global_ctx` is intentionally leaked via `std::mem::forget`.
            unsafe {
                ndk_context::initialize_android_context(vm_ptr, ctx_ptr);
            }
            std::mem::forget(global_ctx);
        });
        if !init_ok {
            return JNI_FALSE;
        }

        if SERVER_STARTED
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_err()
        {
            // Already running (e.g., Activity recreated after configuration change).
            return JNI_TRUE;
        }

        if let Err(e) = std::fs::create_dir_all(&dir) {
            eprintln!("songnest-android-ffi: cannot create {dir}: {e}");
            SERVER_STARTED.store(false, Ordering::SeqCst);
            return JNI_FALSE;
        }

        let backend = match songnest_server::backend_songnestpy(&dir) {
            Ok(b) => b,
            Err(e) => {
                eprintln!("songnest-android-ffi: backend_songnestpy init failed: {e}");
                SERVER_STARTED.store(false, Ordering::SeqCst);
                return JNI_FALSE;
            }
        };

        let bind_port: u16 = u16::try_from(port).unwrap_or(8787);

        std::thread::spawn(move || {
            let rt = match tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .build()
            {
                Ok(rt) => rt,
                Err(e) => {
                    eprintln!("songnest-android-ffi: tokio runtime failed: {e}");
                    SERVER_STARTED.store(false, Ordering::SeqCst);
                    return;
                }
            };
            if let Err(e) = rt.block_on(songnest_server::run(Some(dir), backend, bind_port)) {
                eprintln!("songnest-android-ffi: server exited: {e}");
                SERVER_STARTED.store(false, Ordering::SeqCst);
            }
        });

        JNI_TRUE
    }
}
