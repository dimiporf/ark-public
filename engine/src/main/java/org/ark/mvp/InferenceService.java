package org.ark.mvp;

import android.app.Service;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Message;
import android.os.Messenger;
import android.os.RemoteException;
import org.ark.engine.LocalEngine;

/** Runs MediaPipe in a restartable process separate from the conversation UI. */
public final class InferenceService extends Service {
  private static final int REQUEST_GENERATION = 1;
  private static final int RESPONSE_SUCCESS = 2;
  private static final int RESPONSE_ERROR = 3;
  private static final int RESPONSE_PROGRESS = 4;
  private static final int REQUEST_PREPARE = 5;
  private static final int RESPONSE_READY = 6;
  private static final String KEY_PROMPT = "prompt";
  private static final String KEY_ANSWER = "answer";
  private static final String KEY_ERROR = "error";
  private static final String KEY_STATUS = "status";
  private static final String KEY_PROCESS_ID = "pid";

  private HandlerThread inferenceThread;
  private Messenger endpoint;

  @Override
  public void onCreate() {
    super.onCreate();
    inferenceThread = new HandlerThread("ark-local-inference");
    inferenceThread.start();
    Handler requestHandler =
        new Handler(
            inferenceThread.getLooper(),
            message -> {
              handleRequest(message);
              return true;
            });
    endpoint = new Messenger(requestHandler);
  }

  @Override
  public IBinder onBind(Intent intent) {
    return endpoint.getBinder();
  }

  private void handleRequest(Message request) {
    Messenger reply = request.replyTo;
    if (reply == null) {
      return;
    }

    Message response = Message.obtain();
    Bundle responseData = new Bundle();
    responseData.putInt(KEY_PROCESS_ID, android.os.Process.myPid());

    try {
      String prompt = request.getData().getString(KEY_PROMPT, "");
      if (request.what != REQUEST_PREPARE) {
        LocalEngine.validatePrompt(prompt);
      }
      if (!LocalEngine.isWorkerLoaded()) {
        sendProgress(reply, "Loading the offline model on this phone…");
      }
      LocalEngine.prepareInWorker(getApplicationContext());

      if (request.what == REQUEST_PREPARE) {
        response.what = RESPONSE_READY;
        responseData.putString(KEY_STATUS, "Offline model ready");
      } else if (request.what == REQUEST_GENERATION) {
        sendProgress(reply, "Thinking through your question…");
        responseData.putString(
            KEY_ANSWER, LocalEngine.generateInWorker(getApplicationContext(), prompt));
        response.what = RESPONSE_SUCCESS;
      } else {
        throw new IllegalArgumentException("Unsupported inference request.");
      }
    } catch (Throwable failure) {
      response.what = RESPONSE_ERROR;
      responseData.putString(
          KEY_ERROR,
          failure.getClass().getSimpleName() + ": " + String.valueOf(failure.getMessage()));
    }

    response.setData(responseData);
    send(reply, response);
  }

  private void sendProgress(Messenger reply, String status) {
    Message progress = Message.obtain();
    progress.what = RESPONSE_PROGRESS;
    Bundle progressData = new Bundle();
    progressData.putString(KEY_STATUS, status);
    progressData.putInt(KEY_PROCESS_ID, android.os.Process.myPid());
    progress.setData(progressData);
    send(reply, progress);
  }

  private void send(Messenger reply, Message message) {
    try {
      reply.send(message);
    } catch (RemoteException ignored) {
      // The caller may have closed the chat while inference was running.
    }
  }

  @Override
  public void onDestroy() {
    LocalEngine.releaseInWorker();
    if (inferenceThread != null) {
      inferenceThread.quitSafely();
      inferenceThread = null;
    }
    super.onDestroy();
  }
}
