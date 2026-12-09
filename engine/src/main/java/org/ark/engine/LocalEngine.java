package org.ark.engine;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.Message;
import android.os.Messenger;
import android.os.RemoteException;
import com.google.mediapipe.tasks.genai.llminference.LlmInference;
import java.io.File;
import java.io.IOException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/** Owns the client connection and worker-side lifecycle for local model inference. */
public final class LocalEngine {
  private static final long MODEL_SIZE_BYTES = 546_660_344L;
  private static final int REQUEST_GENERATION = 1;
  private static final int RESPONSE_SUCCESS = 2;
  private static final int RESPONSE_ERROR = 3;
  private static final int RESPONSE_PROGRESS = 4;
  private static final int REQUEST_PREPARE = 5;
  private static final int RESPONSE_READY = 6;
  private static final int MAX_MODEL_CONTEXT_TOKENS = 768;
  private static final int MAX_PROMPT_TOKENS = 640;
  private static final int MAX_PROMPT_CHARS = 6_000;
  private static final long SERVICE_START_TIMEOUT_SECONDS = 20;
  private static final long REQUEST_TIMEOUT_MINUTES = 3;
  private static final Object SERVICE_LOCK = new Object();

  private static Messenger remoteService;
  private static boolean serviceBinding;
  private static boolean serviceBound;
  private static int workerProcessId;
  private static long serviceEpoch;
  private static Context appContext;
  private static LlmInference inference;

  private static final ServiceConnection SERVICE_CONNECTION =
      new ServiceConnection() {
        @Override
        public void onServiceConnected(ComponentName name, android.os.IBinder binder) {
          synchronized (SERVICE_LOCK) {
            if (!serviceBound) {
              return;
            }
            remoteService = new Messenger(binder);
            serviceBinding = false;
            SERVICE_LOCK.notifyAll();
          }
        }

        @Override
        public void onServiceDisconnected(ComponentName name) {
          synchronized (SERVICE_LOCK) {
            if (!serviceBound) {
              return;
            }
            remoteService = null;
            workerProcessId = 0;
            serviceBinding = true;
            SERVICE_LOCK.notifyAll();
          }
        }

        @Override
        public void onBindingDied(ComponentName name) {
          resetServiceConnection();
          synchronized (SERVICE_LOCK) {
            SERVICE_LOCK.notifyAll();
          }
        }

        @Override
        public void onNullBinding(ComponentName name) {
          resetServiceConnection();
          synchronized (SERVICE_LOCK) {
            SERVICE_LOCK.notifyAll();
          }
        }
      };

  private LocalEngine() {}

  public interface ProgressListener {
    void onProgress(String status);
  }

  private static File modelFile(Context context) {
    File externalFiles = context.getExternalFilesDir(null);
    File modelDirectory = externalFiles == null ? context.getFilesDir() : externalFiles;
    return new File(modelDirectory, "ark.task");
  }

  public static boolean isReady(Context context) {
    return modelFile(context).length() == MODEL_SIZE_BYTES;
  }

  /** Generates a response through an isolated service process. */
  public static String generate(Context context, String prompt) throws Exception {
    return generate(context, prompt, null);
  }

  public static String generate(Context context, String prompt, ProgressListener listener)
      throws Exception {
    validatePrompt(prompt);
    if (!isReady(context)) {
      throw new IOException("The local Qwen model is missing or incomplete.");
    }
    appContext = context.getApplicationContext();
    return withRestart(prompt, REQUEST_GENERATION, listener);
  }

  /** Loads or restores the model while chat is open, without starting inference. */
  public static void prepare(Context context, ProgressListener listener) throws Exception {
    if (!isReady(context)) {
      throw new IOException("The local Qwen model is missing or incomplete.");
    }
    appContext = context.getApplicationContext();
    withRestart("", REQUEST_PREPARE, listener);
  }

  private static String withRestart(String prompt, int requestType, ProgressListener listener)
      throws IOException {
    long requestEpoch;
    synchronized (SERVICE_LOCK) {
      requestEpoch = serviceEpoch;
    }

    IOException lastFailure = null;
    for (int attempt = 0; attempt < 2; attempt++) {
      if (isReleased(requestEpoch)) {
        throw new IOException("The chat closed while the model was working.");
      }
      try {
        return requestFromService(prompt, requestType, listener, requestEpoch);
      } catch (IOException failure) {
        lastFailure = failure;
        if (attempt == 0 && !isReleased(requestEpoch)) {
          resetServiceConnection();
        }
      }
    }
    if (lastFailure != null) {
      throw lastFailure;
    }
    throw new IOException("The local inference service could not complete the request.");
  }

  private static boolean isReleased(long requestEpoch) {
    synchronized (SERVICE_LOCK) {
      return requestEpoch != serviceEpoch;
    }
  }

  private static String requestFromService(
      String prompt, int requestType, ProgressListener listener, long requestEpoch)
      throws IOException {
    Messenger target = awaitService();
    CountDownLatch responseReceived = new CountDownLatch(1);
    AtomicReference<String> result = new AtomicReference<>();
    AtomicReference<String> error = new AtomicReference<>();
    Messenger reply =
        new Messenger(
            new Handler(Looper.getMainLooper()) {
              @Override
              public void handleMessage(Message response) {
                Bundle responseData = response.getData();
                synchronized (SERVICE_LOCK) {
                  workerProcessId = responseData.getInt("pid", workerProcessId);
                }

                if (response.what == RESPONSE_PROGRESS) {
                  if (listener != null) {
                    listener.onProgress(responseData.getString("status", "Loading local model…"));
                  }
                  return;
                }
                if (response.what == RESPONSE_SUCCESS) {
                  result.set(responseData.getString("answer", ""));
                } else if (response.what == RESPONSE_READY) {
                  result.set("");
                } else {
                  error.set(responseData.getString("error", "Inference failed."));
                }
                responseReceived.countDown();
              }
            });

    sendRequest(target, requestType, prompt, reply);
    awaitResponse(responseReceived, requestEpoch);
    if (error.get() != null) {
      throw new IOException(error.get());
    }

    String answer = result.get();
    if (requestType == REQUEST_PREPARE) {
      return "";
    }
    if (answer == null || answer.trim().isEmpty()) {
      throw new IOException("The local model returned an empty answer.");
    }
    return answer;
  }

  private static void sendRequest(Messenger target, int requestType, String prompt, Messenger reply)
      throws IOException {
    Message request = Message.obtain(null, requestType);
    Bundle requestData = new Bundle();
    requestData.putString("prompt", prompt);
    request.setData(requestData);
    request.replyTo = reply;
    try {
      target.send(request);
    } catch (RemoteException failure) {
      throw new IOException(
          "The local inference worker disconnected before the request was delivered.", failure);
    }
  }

  private static void awaitResponse(CountDownLatch responseReceived, long requestEpoch)
      throws IOException {
    long deadlineNanos = System.nanoTime() + TimeUnit.MINUTES.toNanos(REQUEST_TIMEOUT_MINUTES);
    while (System.nanoTime() < deadlineNanos) {
      if (isReleased(requestEpoch)) {
        throw new IOException("The chat closed while the model was working.");
      }
      try {
        if (responseReceived.await(500, TimeUnit.MILLISECONDS)) {
          break;
        }
      } catch (InterruptedException failure) {
        Thread.currentThread().interrupt();
        throw new IOException("Inference was interrupted.", failure);
      }
      synchronized (SERVICE_LOCK) {
        if (remoteService == null) {
          throw new IOException("The local inference worker stopped unexpectedly.");
        }
      }
    }
    if (responseReceived.getCount() != 0) {
      throw new IOException("The local inference worker timed out.");
    }
  }

  /** Releases the worker process and its model memory when chat leaves the foreground. */
  public static void release() {
    synchronized (SERVICE_LOCK) {
      serviceEpoch++;
      int processId = workerProcessId;
      workerProcessId = 0;
      boolean wasBound = serviceBound;
      serviceBound = false;
      remoteService = null;
      serviceBinding = false;
      SERVICE_LOCK.notifyAll();

      if (processId > 0) {
        android.os.Process.killProcess(processId);
      }
      if (wasBound) {
        try {
          appContext.unbindService(SERVICE_CONNECTION);
        } catch (IllegalArgumentException ignored) {
          // The system may already have disconnected the worker.
        }
      }
    }
  }

  private static Messenger awaitService() throws IOException {
    long deadlineNanos =
        System.nanoTime() + TimeUnit.SECONDS.toNanos(SERVICE_START_TIMEOUT_SECONDS);
    synchronized (SERVICE_LOCK) {
      if (remoteService == null && !serviceBinding) {
        serviceBinding = true;
        Intent intent = new Intent(appContext, org.ark.mvp.InferenceService.class);
        boolean accepted =
            appContext.bindService(intent, SERVICE_CONNECTION, Context.BIND_AUTO_CREATE);
        if (!accepted) {
          serviceBinding = false;
          throw new IOException("Android could not start the local inference worker.");
        }
        serviceBound = true;
      }

      while (remoteService == null && System.nanoTime() < deadlineNanos) {
        try {
          SERVICE_LOCK.wait(500);
        } catch (InterruptedException failure) {
          Thread.currentThread().interrupt();
          throw new IOException("Waiting for the local inference worker was interrupted.", failure);
        }
      }
      if (remoteService == null) {
        throw new IOException("The local inference worker did not start in time.");
      }
      return remoteService;
    }
  }

  private static void resetServiceConnection() {
    synchronized (SERVICE_LOCK) {
      if (serviceBound) {
        try {
          appContext.unbindService(SERVICE_CONNECTION);
        } catch (IllegalArgumentException ignored) {
          // The system may already have disconnected the worker.
        }
        serviceBound = false;
      }
      remoteService = null;
      workerProcessId = 0;
      serviceBinding = false;
      SERVICE_LOCK.notifyAll();
    }
  }

  /** Called only by the isolated inference service process. */
  public static synchronized String generateInWorker(Context context, String prompt)
      throws Exception {
    validatePrompt(prompt);
    prepareInWorker(context);
    validateTokenCount(prompt);
    return inference.generateResponse(prompt);
  }

  public static synchronized void prepareInWorker(Context context) throws IOException {
    if (!isReady(context)) {
      throw new IOException("The local Qwen model is missing or incomplete.");
    }
    if (inference != null) {
      return;
    }

    LlmInference.LlmInferenceOptions options =
        LlmInference.LlmInferenceOptions.builder()
            .setModelPath(modelFile(context).getAbsolutePath())
            // This bounds prompt plus response context; it is not an output-token cap.
            .setMaxTokens(MAX_MODEL_CONTEXT_TOKENS)
            .build();
    inference = LlmInference.createFromOptions(context.getApplicationContext(), options);
  }

  public static synchronized void releaseInWorker() {
    if (inference == null) {
      return;
    }
    try {
      inference.close();
    } catch (Exception ignored) {
      // The process is shutting down, so there is no recovery action to take here.
    }
    inference = null;
  }

  public static synchronized boolean isWorkerLoaded() {
    return inference != null;
  }

  public static void validatePrompt(String prompt) {
    if (prompt == null || prompt.length() > MAX_PROMPT_CHARS) {
      throw new IllegalArgumentException(
          "This conversation is too long for the local model. "
              + "Start a new conversation and ask again.");
    }
  }

  private static synchronized void validateTokenCount(String prompt) {
    int inputTokens = inference.sizeInTokens(prompt);
    if (inputTokens > MAX_PROMPT_TOKENS) {
      throw new IllegalArgumentException(
          "This question and its recent context exceed the local model limit. "
              + "Start a new conversation or shorten the question and try again.");
    }
  }
}
