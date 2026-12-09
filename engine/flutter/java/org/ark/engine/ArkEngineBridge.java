package org.ark.engine;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One instance per attached FlutterEngine. Channel handlers run on the platform thread. */
public final class ArkEngineBridge implements EventChannel.StreamHandler {
    private static final String METHOD_CHANNEL_NAME = "org.ark.mvp/engine";
    private static final String STATUS_CHANNEL_NAME = "org.ark.mvp/engine/status";
    private static final String METHOD_IS_READY = "isReady";
    private static final String METHOD_PREPARE = "prepare";
    private static final String METHOD_GENERATE = "generate";
    private static final String METHOD_RELEASE = "release";

    private final Context app;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final MethodChannel methods;
    private final EventChannel events;
    private EventChannel.EventSink listener;
    private MethodChannel.Result pendingResult;
    private boolean running;
    private boolean preparing;
    private boolean closed;

    public ArkEngineBridge(Context context, BinaryMessenger messenger) {
        app = context.getApplicationContext();
        methods = new MethodChannel(messenger, METHOD_CHANNEL_NAME);
        events = new EventChannel(messenger, STATUS_CHANNEL_NAME);
        methods.setMethodCallHandler(this::handle);
        events.setStreamHandler(this);
    }

    private void handle(MethodCall call, MethodChannel.Result result) {
        if (closed) {
            result.error("engine_closed", "The local inference engine is closed.", null);
            return;
        }

        switch (call.method) {
            case METHOD_IS_READY:
                result.success(LocalEngine.isReady(app));
                return;
            case METHOD_PREPARE:
                if (!LocalEngine.isReady(app)) {
                    result.error("model_missing", "The local model is missing or incomplete.", null);
                    return;
                }
                if (running) {
                    result.error("busy", "The local model is already working.", null);
                    return;
                }
                running = true;
                preparing = true;
                pendingResult = result;
                emit("loading");
                submit(false, "", result);
                return;
            case METHOD_RELEASE:
                releaseModel();
                result.success(null);
                return;
            case METHOD_GENERATE:
                Object input = call.argument("prompt");
                if (!(input instanceof String) || ((String) input).trim().isEmpty()) {
                    result.error("invalid_prompt", "Enter a question.", null);
                    return;
                }
                try {
                    LocalEngine.validatePrompt((String) input);
                } catch (IllegalArgumentException invalidPrompt) {
                    result.error("invalid_prompt", invalidPrompt.getMessage(), null);
                    return;
                }
                if (running) {
                    result.error("busy", "Another response is being generated.", null);
                    return;
                }
                if (!LocalEngine.isReady(app)) {
                    result.error("model_missing", "The local model is missing or incomplete.", null);
                    return;
                }
                running = true;
                preparing = false;
                pendingResult = result;
                emit("generating");
                submit(true, (String) input, result);
                return;
            default:
                result.notImplemented();
        }
    }

    private void submit(boolean generate, String prompt, MethodChannel.Result result) {
        try {
            worker.execute(() -> {
                try {
                    String output;
                    if (generate) {
                        output = LocalEngine.generate(app, prompt, this::emit);
                    } else {
                        LocalEngine.prepare(app, this::emit);
                        output = "";
                    }
                    main.post(() -> finish(result, output, null));
                } catch (Exception | LinkageError failure) {
                    main.post(() -> finish(result, null, failure));
                }
            });
        } catch (java.util.concurrent.RejectedExecutionException rejected) {
            finish(result, null, rejected);
        }
    }

    private void finish(MethodChannel.Result result, String answer, Throwable failure) {
        if (pendingResult != result) return;

        pendingResult = null;
        running = false;
        boolean wasPreparing = preparing;
        preparing = false;
        if (closed) return;
        emit(failure != null ? "error" : (wasPreparing ? "ready" : "idle"));
        if (failure == null) result.success(answer);
        else result.error("inference_failed", failure.getMessage(), null);
    }

    private void emit(String status) {
        main.post(() -> {
            if (!closed && listener != null) listener.success(status);
        });
    }

    @Override public void onListen(Object arguments, EventChannel.EventSink sink) {
        if (closed) return;
        listener = sink;
        emit(running ? (preparing ? "loading" : "generating") : "idle");
    }

    @Override public void onCancel(Object arguments) { listener = null; }

    public void close() {
        if (closed) return;

        closed = true;
        LocalEngine.release();
        methods.setMethodCallHandler(null);
        events.setStreamHandler(null);
        listener = null;
        running = false;
        if (pendingResult != null) {
            pendingResult.error(
                    "engine_closed",
                    "The Flutter engine detached before inference completed.",
                    null);
            pendingResult = null;
        }
        worker.shutdown();
    }

    /** Drop model memory as soon as the Flutter activity leaves the foreground. */
    public void releaseModel() {
        LocalEngine.release();
        emit("idle");
    }
}
