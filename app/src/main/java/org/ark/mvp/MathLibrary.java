package org.ark.mvp;

import android.content.Context;
import android.util.AtomicFile;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Bundled sample pack. Activation copies it into private, non-backup storage. */
public final class MathLibrary {
  private static final String ASSET_PATH = "modules/math.en.json";
  private static final String INSTALLED_FILE_NAME = "math.en.json";
  private static final String PASSAGES_KEY = "passages";
  private static final int BUFFER_SIZE_BYTES = 4_096;
  private static final Object LOCK = new Object();

  private final Context appContext;
  private final AtomicFile installedPack;

  public MathLibrary(Context context) {
    appContext = context.getApplicationContext();
    installedPack = new AtomicFile(new File(appContext.getNoBackupFilesDir(), INSTALLED_FILE_NAME));
  }

  public boolean isInstalled() {
    synchronized (LOCK) {
      try (InputStream ignored = installedPack.openRead()) {
        return true;
      } catch (IOException failure) {
        return false;
      }
    }
  }

  public void install() throws IOException {
    synchronized (LOCK) {
      byte[] contents;
      try (InputStream input = appContext.getAssets().open(ASSET_PATH)) {
        contents = readFully(input);
      }

      validateModule(contents);
      FileOutputStream output = installedPack.startWrite();
      try {
        output.write(contents);
        installedPack.finishWrite(output);
      } catch (IOException failure) {
        installedPack.failWrite(output);
        throw failure;
      }
    }
  }

  public void remove() throws IOException {
    synchronized (LOCK) {
      installedPack.delete();
      if (isInstalled()) {
        throw new IOException("Could not remove the mathematics module.");
      }
    }
  }

  public Hit retrieve(String question) {
    if (question == null) {
      return null;
    }

    synchronized (LOCK) {
      try (InputStream input = installedPack.openRead()) {
        JSONArray passages =
            new JSONObject(new String(readFully(input), StandardCharsets.UTF_8))
                .getJSONArray(PASSAGES_KEY);
        return findBestPassage(question, passages);
      } catch (IOException | JSONException failure) {
        return null;
      }
    }
  }

  private static void validateModule(byte[] contents) throws IOException {
    try {
      new JSONObject(new String(contents, StandardCharsets.UTF_8)).getJSONArray(PASSAGES_KEY);
    } catch (JSONException failure) {
      throw new IOException("Invalid mathematics module.", failure);
    }
  }

  private static byte[] readFully(InputStream input) throws IOException {
    ByteArrayOutputStream output = new ByteArrayOutputStream();
    byte[] buffer = new byte[BUFFER_SIZE_BYTES];
    int bytesRead;
    while ((bytesRead = input.read(buffer)) != -1) {
      output.write(buffer, 0, bytesRead);
    }
    return output.toByteArray();
  }

  private static Hit findBestPassage(String question, JSONArray passages) throws JSONException {
    String normalizedQuestion = normalize(question);
    Hit bestHit = null;
    int bestScore = 0;

    for (int passageIndex = 0; passageIndex < passages.length(); passageIndex++) {
      JSONObject passage = passages.getJSONObject(passageIndex);
      JSONArray terms = passage.getJSONArray("terms");
      int score = scoreTerms(normalizedQuestion, terms);
      if (score > bestScore) {
        bestScore = score;
        bestHit = new Hit(passage);
      }
    }
    return bestHit;
  }

  private static int scoreTerms(String normalizedQuestion, JSONArray terms) throws JSONException {
    int score = 0;
    for (int termIndex = 0; termIndex < terms.length(); termIndex++) {
      String normalizedTerm = normalize(terms.getString(termIndex));
      Pattern termPattern =
          Pattern.compile(
              "(?<![\\p{L}\\p{N}])" + Pattern.quote(normalizedTerm) + "(?![\\p{L}\\p{N}])");
      if (termPattern.matcher(normalizedQuestion).find()) {
        score++;
      }
    }
    return score;
  }

  private static String normalize(String value) {
    return Normalizer.normalize(value.toLowerCase(Locale.ROOT), Normalizer.Form.NFD)
        .replaceAll("\\p{M}+", "");
  }

  public static final class Hit {
    public final String title;
    public final String text;
    public final String source;
    public final String reviewedAt;
    public final String diagram;

    private Hit(JSONObject passage) throws JSONException {
      title = passage.getString("title");
      text = passage.getString("text");
      source = passage.getString("source");
      reviewedAt = passage.getString("reviewedAt");
      diagram = passage.optString("diagram");
    }
  }
}
