package org.ark.mvp;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.SharedPreferences;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.ark.engine.LocalEngine;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

public class MainActivity extends Activity {
  private int PAPER = 0xfff4f6f2,
      INK = 0xff172d28,
      GREEN = 0xff145a49,
      MUTED = 0xff64756e,
      LINE = 0xffdce4de,
      MINT = 0xffe6f1e9,
      WHITE = Color.WHITE,
      AMBER = 0xffa66a13;
  private static final ExecutorService WORK = Executors.newSingleThreadExecutor();
  private LinearLayout root, feed, state;
  private ScrollView scroll;
  private EditText input;
  private Button send;
  private TextView status, statusDetail;
  private ProgressBar activity;
  private MathLibrary library;
  private SharedPreferences prefs;
  private JSONArray threads;
  private JSONObject current;
  private boolean busy,
      destroyed,
      modelReady,
      chatVisible,
      appVisible,
      modelLoading,
      modelLoaded,
      modelWarmupQueued,
      recoverAfterWarmup;
  private long generationToken;
  private long warmupToken;
  private long startedAt;
  private String progress = "Ready when you are";
  private String progressDetail = "";
  private boolean dark;
  private boolean splashVisible;
  private boolean resumePendingOnLaunch;
  private final Handler splashHandler = new Handler(Looper.getMainLooper());
  private final Runnable leaveSplash =
      () -> {
        if (!destroyed && splashVisible) {
          splashVisible = false;
          showHome();
        }
      };

  @Override
  public void onCreate(Bundle state) {
    super.onCreate(state);
    getWindow().setStatusBarColor(INK);
    getWindow().setNavigationBarColor(PAPER);
    library = new MathLibrary(this);
    prefs = getSharedPreferences("ark_local", MODE_PRIVATE);
    resumePendingOnLaunch = state == null && prefs.getBoolean("pendingAnswer", false);
    try {
      threads = new JSONArray(prefs.getString("threads", "[]"));
    } catch (JSONException e) {
      threads = new JSONArray();
    }
    current = threads.optJSONObject(0);
    if (current == null) fresh();
    showSplash();
  }

  private void showHome() {
    if (prefs.getBoolean("setup", false)) {
      if (resumePendingOnLaunch) {
        resumePendingOnLaunch = false;
        recoverAfterWarmup = true;
      }
      chat();
    } else setup();
  }

  private void showSplash() {
    splashVisible = true;
    getWindow().setStatusBarColor(0xff102f28);
    getWindow().setNavigationBarColor(0xff102f28);
    getWindow().getDecorView().setSystemUiVisibility(0);
    FrameLayout screen = new FrameLayout(this);
    ImageView background = new ImageView(this);
    background.setImageResource(R.drawable.ark_splash_background);
    background.setScaleType(ImageView.ScaleType.CENTER_CROP);
    screen.addView(background, new FrameLayout.LayoutParams(-1, -1));
    View shade = new View(this);
    shade.setBackground(
        new android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
            new int[] {0x220b1e19, 0xc80b1e19, 0xf20b1e19}));
    screen.addView(shade, new FrameLayout.LayoutParams(-1, -1));
    LinearLayout content = new LinearLayout(this);
    content.setOrientation(LinearLayout.VERTICAL);
    content.setGravity(Gravity.CENTER_HORIZONTAL | Gravity.BOTTOM);
    content.setPadding(dp(30), dp(40), dp(30), dp(88));
    FrameLayout.LayoutParams contentLp = new FrameLayout.LayoutParams(-1, -1);
    screen.addView(content, contentLp);
    LinearLayout brand = new LinearLayout(this);
    brand.setGravity(Gravity.CENTER_VERTICAL);
    ImageView mark = new ImageView(this);
    mark.setImageResource(R.drawable.ark_mark);
    brand.addView(mark, new LinearLayout.LayoutParams(dp(54), dp(54)));
    TextView word = label("ARK", 34, Color.WHITE);
    word.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    word.setPadding(dp(12), 0, 0, 0);
    brand.addView(word);
    content.addView(brand);
    TextView expansion = label("ADAPTIVE RESOURCE KNOWLEDGE", 14, 0xffd0e7d5);
    expansion.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    expansion.setLetterSpacing(.12f);
    expansion.setGravity(Gravity.CENTER);
    LinearLayout.LayoutParams expansionLp = new LinearLayout.LayoutParams(-1, -2);
    expansionLp.topMargin = dp(18);
    content.addView(expansion, expansionLp);
    TextView tagline = label("Practical knowledge, ready when you need it.", 16, Color.WHITE);
    tagline.setGravity(Gravity.CENTER);
    LinearLayout.LayoutParams tagLp = new LinearLayout.LayoutParams(-1, -2);
    tagLp.topMargin = dp(10);
    content.addView(tagline, tagLp);
    setContentView(screen);
    splashHandler.removeCallbacks(leaveSplash);
    splashHandler.postDelayed(leaveSplash, 1700);
  }

  @Override
  public void onConfigurationChanged(Configuration configuration) {
    super.onConfigurationChanged(configuration);
    if (prefs == null) return;
    if (splashVisible) showSplash();
    else showHome();
  }

  @Override
  public void onStart() {
    super.onStart();
    appVisible = true;
    if (chatVisible) beginModelWarmup(prefs != null && prefs.getBoolean("pendingAnswer", false));
  }

  @Override
  public void onStop() {
    appVisible = false;
    if (chatVisible) {
      LocalEngine.release();
      modelLoaded = false;
      modelLoading = false;
      modelWarmupQueued = false;
      warmupToken++;
      if (busy) {
        busy = false;
        generationToken++;
      }
    }
    super.onStop();
  }

  @Override
  public void onDestroy() {
    destroyed = true;
    splashHandler.removeCallbacks(leaveSplash);
    super.onDestroy();
  }

  private int dp(int n) {
    return Math.round(getResources().getDisplayMetrics().density * n);
  }

  private JSONObject obj(String... pairs) {
    JSONObject o = new JSONObject();
    try {
      for (int i = 0; i < pairs.length; i += 2) o.put(pairs[i], pairs[i + 1]);
    } catch (JSONException e) {
      throw new IllegalStateException(e);
    }
    return o;
  }

  private void fresh() {
    current = obj("id", UUID.randomUUID().toString(), "title", "New conversation");
    try {
      current.put("messages", new JSONArray());
    } catch (JSONException e) {
      throw new IllegalStateException(e);
    }
  }

  private void save() {
    JSONArray a = new JSONArray();
    a.put(current);
    for (int i = 0; i < threads.length() && a.length() < 5; i++) {
      JSONObject old = threads.optJSONObject(i);
      if (old != null && !old.optString("id").equals(current.optString("id"))) a.put(old);
    }
    threads = a;
    prefs.edit().putString("threads", a.toString()).commit();
  }

  private void base() {
    dark =
        (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
            == Configuration.UI_MODE_NIGHT_YES;
    if (dark) {
      PAPER = 0xff101814;
      INK = 0xffedf5ef;
      GREEN = 0xff8bc9a6;
      MUTED = 0xffa8b8ae;
      LINE = 0xff34443b;
      MINT = 0xff1d2b23;
      WHITE = 0xff1a241e;
      AMBER = 0xffffc66d;
    } else {
      PAPER = 0xfff4f6f2;
      INK = 0xff172d28;
      GREEN = 0xff145a49;
      MUTED = 0xff64756e;
      LINE = 0xffdce4de;
      MINT = 0xffe6f1e9;
      WHITE = Color.WHITE;
      AMBER = 0xffa66a13;
    }
    getWindow().setStatusBarColor(dark ? PAPER : INK);
    getWindow().setNavigationBarColor(PAPER);
    getWindow()
        .getDecorView()
        .setSystemUiVisibility(
            dark
                ? 0
                : View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
    LinearLayout host = new LinearLayout(this);
    host.setOrientation(LinearLayout.HORIZONTAL);
    host.setGravity(Gravity.CENTER_HORIZONTAL);
    host.setBackgroundColor(PAPER);
    root = new LinearLayout(this);
    root.setOrientation(1);
    root.setBackgroundColor(PAPER);
    float widthDp =
        getResources().getDisplayMetrics().widthPixels / getResources().getDisplayMetrics().density;
    int contentWidth = widthDp >= 820 ? dp(760) : ViewGroup.LayoutParams.MATCH_PARENT;
    host.addView(
        root, new LinearLayout.LayoutParams(contentWidth, ViewGroup.LayoutParams.MATCH_PARENT));
    if (android.os.Build.VERSION.SDK_INT >= 30)
      host.setOnApplyWindowInsetsListener(
          (v, i) -> {
            android.graphics.Insets s =
                i.getInsets(
                    WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout()
                        | WindowInsets.Type.ime());
            v.setPadding(dp(16) + s.left, dp(8) + s.top, dp(16) + s.right, dp(8) + s.bottom);
            return i;
          });
    setContentView(host);
  }

  private TextView label(String t, int size, int color) {
    TextView v = new TextView(this);
    v.setText(t);
    v.setTextColor(color);
    v.setTextSize(size);
    return v;
  }

  private Button button(String text, Runnable action) {
    Button b = new Button(this);
    b.setText(text);
    b.setAllCaps(false);
    b.setTextColor(GREEN);
    b.setBackground(tinted(WHITE, LINE, 14));
    b.setPadding(dp(12), dp(8), dp(12), dp(8));
    b.setOnClickListener(v -> action.run());
    return b;
  }

  private GradientDrawable shape(int color, int stroke, int radius) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(color);
    d.setCornerRadius(dp(radius));
    if (stroke != 0) d.setStroke(dp(1), stroke);
    return d;
  }

  private RippleDrawable tinted(int color, int stroke, int radius) {
    return new RippleDrawable(
        ColorStateList.valueOf(0x22335544), shape(color, stroke, radius), null);
  }

  private TextView caption(String text) {
    TextView v = label(text, 12, MUTED);
    v.setLetterSpacing(.035f);
    return v;
  }

  private LinearLayout card() {
    LinearLayout c = new LinearLayout(this);
    c.setOrientation(1);
    c.setPadding(dp(14), dp(12), dp(14), dp(12));
    c.setBackground(tinted(WHITE, LINE, 16));
    return c;
  }

  private void title(String t) {
    TextView v = label(t, 26, INK);
    v.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    root.addView(v);
  }

  private static final class LibraryItem {
    final String id, title, description, icon;
    final boolean prototype;

    LibraryItem(String id, String title, String description, String icon, boolean prototype) {
      this.id = id;
      this.title = title;
      this.description = description;
      this.icon = icon;
      this.prototype = prototype;
    }
  }

  private java.util.List<LibraryItem> libraryCatalog() {
    return java.util.Arrays.asList(
        new LibraryItem(
            "math", "Mathematics", "Core concepts, worked examples and diagrams.", "math", true),
        new LibraryItem(
            "first_aid", "First aid", "Practical care and emergency response.", "first_aid", false),
        new LibraryItem(
            "water", "Water & sanitation", "Finding, treating and storing water.", "water", false),
        new LibraryItem("food", "Food & cooking", "Food safety and cooking basics.", "food", false),
        new LibraryItem("growing", "Food growing", "Growing and storing food.", "growing", false),
        new LibraryItem(
            "shelter", "Shelter", "Safe shelter and weather protection.", "shelter", false),
        new LibraryItem(
            "energy", "Fire & energy", "Fire safety and basic energy.", "energy", false),
        new LibraryItem(
            "tools", "Tools & repairs", "Tools, maintenance and repairs.", "tools", false),
        new LibraryItem(
            "navigation", "Navigation", "Orientation and route finding.", "navigation", false),
        new LibraryItem(
            "communication",
            "Communications",
            "Radios and sharing information.",
            "communication",
            false));
  }

  private int moduleIcon(String name) {
    switch (name) {
      case "first_aid":
        return R.drawable.ic_first_aid;
      case "water":
        return R.drawable.ic_water;
      case "food":
        return R.drawable.ic_food;
      case "growing":
        return R.drawable.ic_growing;
      case "shelter":
        return R.drawable.ic_shelter;
      case "energy":
        return R.drawable.ic_energy;
      case "tools":
        return R.drawable.ic_tools;
      case "navigation":
        return R.drawable.ic_navigation;
      case "communication":
        return R.drawable.ic_communication;
      default:
        return R.drawable.ic_math;
    }
  }

  private LinearLayout moduleTile(LibraryItem item, boolean compact) {
    LinearLayout outer = new LinearLayout(this);
    outer.setOrientation(compact ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
    outer.setGravity(Gravity.CENTER);
    outer.setPadding(
        dp(compact ? 3 : 6), dp(compact ? 2 : 8), dp(compact ? 3 : 6), dp(compact ? 2 : 8));
    outer.setBackground(tinted(WHITE, LINE, 18));
    ImageView icon = new ImageView(this);
    icon.setImageResource(moduleIcon(item.icon));
    icon.setImageTintList(ColorStateList.valueOf(GREEN));
    int iconSize = dp(compact ? 20 : 34);
    icon.setPadding(
        dp(compact ? 4 : 8), dp(compact ? 4 : 8), dp(compact ? 4 : 8), dp(compact ? 4 : 8));
    icon.setBackground(shape(MINT, 0, 12));
    LinearLayout.LayoutParams iconLp = new LinearLayout.LayoutParams(iconSize, iconSize);
    if (compact) iconLp.rightMargin = dp(5);
    else iconLp.bottomMargin = dp(3);
    outer.addView(icon, iconLp);
    LinearLayout details = new LinearLayout(this);
    details.setGravity(compact ? Gravity.CENTER_VERTICAL : Gravity.CENTER_HORIZONTAL);
    details.setOrientation(compact ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
    if (compact) outer.addView(details, new LinearLayout.LayoutParams(0, -2, 1));
    else outer.addView(details, new LinearLayout.LayoutParams(-1, 0, 1));
    TextView title = label(item.title, compact ? 12 : 15, INK);
    title.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    if (!compact) title.setGravity(Gravity.CENTER);
    if (compact) details.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
    else details.addView(title);
    boolean installed = item.prototype && library.isInstalled();
    TextView badge =
        label(
            item.prototype ? (installed ? "Installed" : "Add") : "Soon",
            compact ? 9 : 11,
            item.prototype ? GREEN : AMBER);
    badge.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    if (!compact) badge.setGravity(Gravity.CENTER);
    if (compact) badge.setPadding(dp(4), 0, 0, 0);
    details.addView(badge);
    outer.setOnClickListener(
        v -> {
          if (!item.prototype) {
            Toast.makeText(this, "This library pack will be added later.", Toast.LENGTH_SHORT)
                .show();
            return;
          }
          try {
            if (library.isInstalled()) library.remove();
            else library.install();
            setup();
          } catch (Exception e) {
            alert("Library update failed", String.valueOf(e.getMessage()));
          }
        });
    return outer;
  }

  private void setup() {
    chatVisible = false;
    if (modelLoaded || modelLoading || modelWarmupQueued) {
      LocalEngine.release();
      modelLoaded = false;
      modelLoading = false;
      modelWarmupQueued = false;
    }
    base();
    LinearLayout brand = new LinearLayout(this);
    brand.setGravity(Gravity.CENTER_VERTICAL);
    brand.setPadding(dp(2), 0, dp(2), dp(5));
    root.addView(brand);
    ImageView mark = new ImageView(this);
    mark.setImageResource(R.drawable.ark_mark);
    brand.addView(mark, new LinearLayout.LayoutParams(dp(34), dp(34)));
    TextView word = label("ARK", 20, INK);
    word.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    word.setPadding(dp(8), 0, 0, 0);
    brand.addView(word);
    float heightDp =
        getResources().getDisplayMetrics().heightPixels
            / getResources().getDisplayMetrics().density;
    boolean compact = heightDp < 500;
    LinearLayout grid = new LinearLayout(this);
    grid.setOrientation(LinearLayout.VERTICAL);
    root.addView(grid, new LinearLayout.LayoutParams(-1, 0, 1));
    java.util.List<LibraryItem> items = libraryCatalog();
    for (int r = 0; r < 5; r++) {
      LinearLayout row = new LinearLayout(this);
      row.setOrientation(LinearLayout.HORIZONTAL);
      LinearLayout.LayoutParams rowLp = new LinearLayout.LayoutParams(-1, 0, 1);
      rowLp.topMargin = dp(2);
      rowLp.bottomMargin = dp(2);
      grid.addView(row, rowLp);
      for (int c = 0; c < 2; c++) {
        LibraryItem item = items.get(r * 2 + c);
        LinearLayout.LayoutParams tileLp = new LinearLayout.LayoutParams(0, -1, 1);
        tileLp.leftMargin = dp(3);
        tileLp.rightMargin = dp(3);
        row.addView(moduleTile(item, compact), tileLp);
      }
    }
    Button open =
        button(
            "Open chat",
            () -> {
              try {
                prefs.edit().putBoolean("setup", true).apply();
                chat();
              } catch (Exception e) {
                alert("Library unavailable", e.toString());
              }
            });
    open.setTextColor(WHITE);
    open.setTextSize(15);
    open.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    open.setBackground(tinted(GREEN, 0, 14));
    LinearLayout.LayoutParams openLp = new LinearLayout.LayoutParams(-1, dp(compact ? 42 : 46));
    openLp.topMargin = dp(4);
    openLp.bottomMargin = dp(1);
    root.addView(open, openLp);
  }

  private AlertDialog.Builder dialog() {
    return new AlertDialog.Builder(
        this,
        dark
            ? android.R.style.Theme_Material_Dialog_Alert
            : android.R.style.Theme_Material_Light_Dialog_Alert);
  }

  private void alert(String title, String message) {
    dialog().setTitle(title).setMessage(message).setPositiveButton("Close", null).show();
  }

  private void chat() {
    chatVisible = true;
    base();
    LinearLayout bar = new LinearLayout(this);
    bar.setGravity(Gravity.CENTER_VERTICAL);
    bar.setPadding(0, 0, 0, dp(6));
    root.addView(bar);
    ImageView mark = new ImageView(this);
    mark.setImageResource(R.drawable.ark_mark);
    bar.addView(mark, new LinearLayout.LayoutParams(dp(36), dp(36)));
    TextView brand = label("ARK", 23, INK);
    brand.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    brand.setPadding(dp(8), 0, 0, 0);
    bar.addView(brand, new LinearLayout.LayoutParams(0, -2, 1));
    bar.addView(
        button(
            "Recent",
            () -> {
              if (!busy) recent();
            }));
    bar.addView(
        button(
            "Library",
            () -> {
              if (!busy) setup();
            }));
    state = card();
    state.setVisibility(View.GONE);
    state.setPadding(dp(12), dp(9), dp(12), dp(9));
    state.setBackground(tinted(MINT, 0, 14));
    LinearLayout.LayoutParams stateLp = new LinearLayout.LayoutParams(-1, -2);
    stateLp.bottomMargin = dp(8);
    root.addView(state, stateLp);
    LinearLayout statusRow = new LinearLayout(this);
    statusRow.setGravity(Gravity.CENTER_VERTICAL);
    state.addView(statusRow);
    activity = new ProgressBar(this, null, android.R.attr.progressBarStyleSmall);
    activity.setIndeterminate(true);
    LinearLayout.LayoutParams spinnerLp = new LinearLayout.LayoutParams(dp(18), dp(18));
    spinnerLp.rightMargin = dp(8);
    statusRow.addView(activity, spinnerLp);
    status = label("", 14, GREEN);
    status.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    statusRow.addView(status);
    statusDetail = label("", 12, MUTED);
    state.addView(statusDetail);
    scroll = new ScrollView(this);
    root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
    feed = new LinearLayout(this);
    feed.setOrientation(1);
    scroll.addView(feed);
    LinearLayout composer = card();
    composer.setPadding(dp(8), dp(4), dp(8), dp(4));
    root.addView(composer, new LinearLayout.LayoutParams(-1, -2));
    LinearLayout row = new LinearLayout(this);
    row.setGravity(Gravity.CENTER_VERTICAL);
    composer.addView(row);
    input = new EditText(this);
    input.setSingleLine(true);
    input.setHint("Ask a question…");
    input.setTextColor(INK);
    input.setHintTextColor(MUTED);
    input.setBackgroundColor(Color.TRANSPARENT);
    input.setPadding(dp(8), dp(8), dp(8), dp(8));
    input.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEND);
    input.setOnEditorActionListener(
        (v, id, event) -> {
          if (id == android.view.inputmethod.EditorInfo.IME_ACTION_SEND) {
            ask();
            return true;
          }
          return false;
        });
    row.addView(input, new LinearLayout.LayoutParams(0, -2, 1));
    send = button("Send", this::ask);
    row.addView(send);
    render();
    if (appVisible) beginModelWarmup(recoverAfterWarmup);
  }

  private void beginModelWarmup(boolean recoverAfter) {
    recoverAfterWarmup |= recoverAfter;
    if (!chatVisible || !appVisible || destroyed || !LocalEngine.isReady(this)) return;
    if (modelLoaded) {
      if (recoverAfterWarmup) {
        recoverAfterWarmup = false;
        recoverPendingAnswer();
      }
      return;
    }
    if (modelWarmupQueued) return;
    modelWarmupQueued = true;
    modelLoading = true;
    long token = ++warmupToken;
    progress = "Loading the offline model…";
    progressDetail = "Preparing ARK on this phone. Your questions stay on this device.";
    render();
    WORK.execute(
        () -> {
          try {
            LocalEngine.prepare(getApplicationContext(), stage -> showModelProgress(stage, token));
            runOnUiThread(
                () -> {
                  if (destroyed || !chatVisible || token != warmupToken) return;
                  modelWarmupQueued = false;
                  modelLoading = false;
                  modelLoaded = true;
                  progress = "Offline model ready";
                  progressDetail = "Ready for your question.";
                  render();
                  if (recoverAfterWarmup) {
                    recoverAfterWarmup = false;
                    recoverPendingAnswer();
                  }
                });
          } catch (Throwable failure) {
            runOnUiThread(
                () -> {
                  if (destroyed || !chatVisible || token != warmupToken) return;
                  modelWarmupQueued = false;
                  modelLoading = false;
                  modelLoaded = false;
                  progress = "Model could not be loaded";
                  progressDetail =
                      "The saved conversation is safe. Try sending your question again.";
                  render();
                });
          }
        });
  }

  private void showModelProgress(String stage, long token) {
    runOnUiThread(
        () -> {
          if (!destroyed && chatVisible && appVisible && token == warmupToken) {
            progress = stage;
            progressDetail = "Preparing ARK on this phone. Your questions stay on this device.";
            render();
          }
        });
  }

  private void showInferenceProgress(String stage) {
    runOnUiThread(
        () -> {
          if (!destroyed && chatVisible && appVisible) {
            progress = stage;
            progressDetail = "Your question and conversation context stay on this device.";
            render();
          }
        });
  }

  private void recent() {
    final Dialog picker = new Dialog(this);
    LinearLayout panel = new LinearLayout(this);
    panel.setOrientation(LinearLayout.VERTICAL);
    panel.setPadding(dp(18), dp(16), dp(18), dp(18));
    panel.setBackground(shape(WHITE, LINE, 24));
    LinearLayout heading = new LinearLayout(this);
    heading.setGravity(Gravity.CENTER_VERTICAL);
    TextView title = label("Recent", 22, INK);
    title.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    heading.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
    TextView close = label("×", 26, MUTED);
    close.setGravity(Gravity.CENTER);
    close.setContentDescription("Close recent conversations");
    close.setBackground(tinted(MINT, 0, 18));
    heading.addView(close, new LinearLayout.LayoutParams(dp(40), dp(40)));
    close.setOnClickListener(v -> picker.dismiss());
    panel.addView(heading);
    TextView description = label("Pick up where you left off", 13, MUTED);
    LinearLayout.LayoutParams descriptionLp = new LinearLayout.LayoutParams(-1, -2);
    descriptionLp.topMargin = dp(3);
    descriptionLp.bottomMargin = dp(12);
    panel.addView(description, descriptionLp);
    Button freshButton =
        button(
            "＋  New conversation",
            () -> {
              fresh();
              picker.dismiss();
              chat();
            });
    freshButton.setTextColor(WHITE);
    freshButton.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    freshButton.setBackground(tinted(GREEN, 0, 14));
    LinearLayout.LayoutParams freshLp = new LinearLayout.LayoutParams(-1, -2);
    freshLp.bottomMargin = dp(12);
    panel.addView(freshButton, freshLp);
    ScrollView list = new ScrollView(this);
    list.setFillViewport(false);
    list.setClipToPadding(false);
    panel.addView(
        list,
        new LinearLayout.LayoutParams(
            -1, threads.length() == 0 ? -2 : dp(Math.min(360, threads.length() * 78))));
    LinearLayout rows = new LinearLayout(this);
    rows.setOrientation(LinearLayout.VERTICAL);
    list.addView(rows);
    if (threads.length() == 0) {
      TextView empty = label("No saved conversations yet", 14, MUTED);
      empty.setGravity(Gravity.CENTER);
      empty.setPadding(0, dp(24), 0, dp(24));
      rows.addView(empty);
    }
    populateRecentRows(rows, picker);
    picker.setContentView(panel);
    picker.setCancelable(true);
    picker.setCanceledOnTouchOutside(true);
    Window window = picker.getWindow();
    if (window != null) {
      window.setBackgroundDrawableResource(android.R.color.transparent);
      window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
      WindowManager.LayoutParams lp = window.getAttributes();
      lp.dimAmount = .45f;
      window.setAttributes(lp);
    }
    picker.show();
    if (window != null) {
      float density = getResources().getDisplayMetrics().density;
      float width = getResources().getDisplayMetrics().widthPixels / density;
      float height = getResources().getDisplayMetrics().heightPixels / density;
      int desiredHeight =
          threads.length() == 0 ? 280 : 250 + Math.max(0, Math.min(threads.length(), 5) - 1) * 78;
      int availableHeight = (int) Math.min(620, Math.max(280, height - 80));
      window.setLayout(
          dp((int) Math.min(560, Math.max(280, width - 40))),
          dp(Math.min(desiredHeight, availableHeight)));
    }
  }

  private void populateRecentRows(LinearLayout rows, Dialog picker) {
    rows.removeAllViews();
    if (threads.length() == 0) {
      TextView empty = label("No saved conversations yet", 14, MUTED);
      empty.setGravity(Gravity.CENTER);
      empty.setPadding(0, dp(24), 0, dp(24));
      rows.addView(empty);
      return;
    }
    for (int i = 0; i < threads.length(); i++) {
      JSONObject thread = threads.optJSONObject(i);
      if (thread == null) continue;
      String id = thread.optString("id");
      FrameLayout swipeFrame = new FrameLayout(this);
      LinearLayout deleteAction = new LinearLayout(this);
      deleteAction.setOrientation(LinearLayout.VERTICAL);
      deleteAction.setGravity(Gravity.CENTER);
      deleteAction.setBackground(shape(0xffa43d35, 0, 16));
      deleteAction.setContentDescription("Delete conversation");
      deleteAction.setFocusable(true);
      deleteAction.setClickable(true);
      TextView deleteIcon = label("×", 25, Color.WHITE);
      deleteIcon.setGravity(Gravity.CENTER);
      deleteAction.addView(deleteIcon);
      TextView deleteLabel = label("Delete", 11, Color.WHITE);
      deleteLabel.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
      deleteLabel.setGravity(Gravity.CENTER);
      deleteAction.addView(deleteLabel);
      LinearLayout item = new LinearLayout(this);
      item.setOrientation(LinearLayout.VERTICAL);
      item.setPadding(dp(14), dp(12), dp(14), dp(12));
      item.setBackground(tinted(WHITE, LINE, 16));
      TextView itemTitle = label(thread.optString("title", "Conversation"), 16, INK);
      itemTitle.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
      itemTitle.setMaxLines(1);
      itemTitle.setEllipsize(android.text.TextUtils.TruncateAt.END);
      item.addView(itemTitle);
      JSONArray messages = thread.optJSONArray("messages");
      String preview = "No messages yet";
      if (messages != null) {
        for (int j = messages.length() - 1; j >= 0; j--) {
          JSONObject msg = messages.optJSONObject(j);
          if (msg != null && "user".equals(msg.optString("role"))) {
            preview = msg.optString("body");
            break;
          }
        }
      }
      TextView detail = label(preview, 13, MUTED);
      detail.setMaxLines(1);
      detail.setEllipsize(android.text.TextUtils.TruncateAt.END);
      LinearLayout.LayoutParams detailLp = new LinearLayout.LayoutParams(-1, -2);
      detailLp.topMargin = dp(4);
      item.addView(detail, detailLp);
      swipeFrame.addView(item, new FrameLayout.LayoutParams(-1, -2));
      FrameLayout.LayoutParams hintLp =
          new FrameLayout.LayoutParams(dp(80), -1, Gravity.RIGHT | Gravity.CENTER_VERTICAL);
      swipeFrame.addView(deleteAction, hintLp);
      deleteAction.setTranslationX(dp(80));
      LinearLayout.LayoutParams itemLp = new LinearLayout.LayoutParams(-1, -2);
      itemLp.bottomMargin = dp(8);
      rows.addView(swipeFrame, itemLp);
      item.setClickable(true);
      item.setFocusable(true);
      item.setOnClickListener(
          v -> {
            int index = findThreadIndex(id);
            if (index >= 0) {
              current = threads.optJSONObject(index);
              save();
              picker.dismiss();
              chat();
            }
          });
      final float[] down = {0, 0};
      final boolean[] wasOpen = {false};
      final boolean[] swiping = {false};
      deleteAction.setOnClickListener(v -> confirmDeleteThread(id, rows, picker));
      item.setOnTouchListener(
          (v, event) -> {
            switch (event.getActionMasked()) {
              case MotionEvent.ACTION_DOWN:
                down[0] = event.getRawX();
                down[1] = event.getRawY();
                wasOpen[0] = deleteAction.getTranslationX() < dp(40);
                swiping[0] = false;
                return true;
              case MotionEvent.ACTION_MOVE:
                {
                  float dx = event.getRawX() - down[0], dy = event.getRawY() - down[1];
                  if (Math.abs(dx) > dp(8) && Math.abs(dx) > Math.abs(dy)) {
                    swiping[0] = true;
                    return true;
                  }
                  if (Math.abs(dy) > dp(12) && Math.abs(dy) > Math.abs(dx)) return false;
                  return true;
                }
              case MotionEvent.ACTION_UP:
                {
                  float dx = event.getRawX() - down[0];
                  if (swiping[0]) {
                    boolean open = wasOpen[0] ? dx < dp(40) : dx < -dp(40);
                    animateRecentReveal(item, deleteAction, open);
                  } else if (wasOpen[0]) {
                    if (event.getX() > item.getWidth() - dp(80))
                      confirmDeleteThread(id, rows, picker);
                    else animateRecentReveal(item, deleteAction, false);
                  } else item.performClick();
                  return true;
                }
              case MotionEvent.ACTION_CANCEL:
                return true;
            }
            return true;
          });
    }
  }

  private void animateRecentReveal(LinearLayout item, View deleteAction, boolean open) {
    int left = item.getPaddingLeft(),
        top = item.getPaddingTop(),
        right = dp(14) + (open ? dp(80) : 0),
        bottom = item.getPaddingBottom();
    item.setPadding(left, top, right, bottom);
    deleteAction.animate().cancel();
    deleteAction
        .animate()
        .translationX(open ? 0 : dp(80))
        .setDuration(open ? 125 : 105)
        .setInterpolator(new android.view.animation.DecelerateInterpolator())
        .start();
  }

  private int findThreadIndex(String id) {
    for (int i = 0; i < threads.length(); i++) {
      JSONObject t = threads.optJSONObject(i);
      if (t != null && id.equals(t.optString("id"))) return i;
    }
    return -1;
  }

  private void confirmDeleteThread(String id, LinearLayout rows, Dialog picker) {
    JSONObject thread = null;
    int index = findThreadIndex(id);
    if (index >= 0) thread = threads.optJSONObject(index);
    String title =
        thread == null ? "this conversation" : thread.optString("title", "this conversation");
    final Dialog confirm = new Dialog(this);
    LinearLayout content = new LinearLayout(this);
    content.setOrientation(LinearLayout.VERTICAL);
    content.setPadding(dp(20), dp(18), dp(20), dp(16));
    content.setBackground(shape(WHITE, LINE, 22));
    TextView heading = label("Delete conversation?", 20, INK);
    heading.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
    content.addView(heading);
    TextView message = label("“" + title + "” will be removed from Recent.", 14, MUTED);
    LinearLayout.LayoutParams msgLp = new LinearLayout.LayoutParams(-1, -2);
    msgLp.topMargin = dp(8);
    msgLp.bottomMargin = dp(18);
    content.addView(message, msgLp);
    LinearLayout actions = new LinearLayout(this);
    actions.setGravity(Gravity.RIGHT | Gravity.CENTER_VERTICAL);
    Button cancel = button("Keep conversation", () -> confirm.dismiss());
    cancel.setTextSize(14);
    cancel.setMinHeight(dp(44));
    cancel.setPadding(dp(12), 0, dp(12), 0);
    actions.addView(cancel);
    Button delete =
        button(
            "Delete",
            () -> {
              int removeIndex = findThreadIndex(id);
              if (removeIndex < 0) return;
              JSONArray kept = new JSONArray();
              for (int i = 0; i < threads.length(); i++) {
                JSONObject t = threads.optJSONObject(i);
                if (t != null && !id.equals(t.optString("id"))) kept.put(t);
              }
              threads = kept;
              if (current != null && id.equals(current.optString("id"))) {
                current = threads.optJSONObject(0);
                if (current == null) fresh();
              }
              prefs.edit().putString("threads", threads.toString()).commit();
              confirm.dismiss();
              populateRecentRows(rows, picker);
            });
    delete.setTextSize(14);
    delete.setTextColor(Color.WHITE);
    delete.setMinHeight(dp(44));
    delete.setPadding(dp(16), 0, dp(16), 0);
    delete.setBackground(tinted(0xffa43d35, 0, 14));
    LinearLayout.LayoutParams deleteLp = new LinearLayout.LayoutParams(-2, -2);
    deleteLp.leftMargin = dp(8);
    actions.addView(delete, deleteLp);
    content.addView(actions);
    confirm.setContentView(content);
    confirm.setCancelable(true);
    Window confirmWindow = confirm.getWindow();
    if (confirmWindow != null) {
      confirmWindow.setBackgroundDrawableResource(android.R.color.transparent);
      confirmWindow.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
      WindowManager.LayoutParams attrs = confirmWindow.getAttributes();
      attrs.dimAmount = .35f;
      confirmWindow.setAttributes(attrs);
    }
    confirm.show();
    if (confirmWindow != null) {
      float density = getResources().getDisplayMetrics().density;
      int width = (int) (getResources().getDisplayMetrics().widthPixels / density);
      confirmWindow.setLayout(
          dp(Math.min(520, width - 40)), WindowManager.LayoutParams.WRAP_CONTENT);
    }
  }

  private void render() {
    modelReady = LocalEngine.isReady(this);
    boolean showStatus = busy || modelLoading;
    status.setText(showStatus ? progress : (modelReady ? "Ready" : "Model file not found"));
    state.setVisibility(showStatus ? View.VISIBLE : View.GONE);
    activity.setVisibility(showStatus ? View.VISIBLE : View.GONE);
    statusDetail.setText(showStatus ? progressDetail : "");
    statusDetail.setVisibility(showStatus ? View.VISIBLE : View.GONE);
    feed.removeAllViews();
    send.setEnabled(!busy);
    input.setEnabled(!busy);
    JSONArray msgs = current.optJSONArray("messages");
    if (msgs.length() == 0) {
      LinearLayout welcome = card();
      welcome.setPadding(dp(18), dp(18), dp(18), dp(18));
      welcome.setBackground(tinted(WHITE, LINE, 18));
      TextView empty = label("What would you like to know?", 23, INK);
      empty.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
      welcome.addView(empty);
      feed.addView(welcome);
    }
    for (int i = 0; i < msgs.length(); i++) {
      JSONObject m = msgs.optJSONObject(i);
      boolean user = m.optString("role").equals("user");
      LinearLayout box = new LinearLayout(this);
      box.setOrientation(1);
      box.setPadding(dp(14), dp(12), dp(14), dp(12));
      int userSurface = dark ? 0xff26372e : 0xffe6f1e9;
      box.setBackground(tinted(user ? userSurface : WHITE, user ? 0 : LINE, 16));
      LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
      lp.setMargins(user ? dp(30) : 0, dp(8), user ? 0 : dp(10), 0);
      feed.addView(box, lp);
      box.addView(label(user ? "YOU" : "ARK", 12, user ? MUTED : GREEN));
      TextView body = label(m.optString("body"), 16, INK);
      body.setTextIsSelectable(true);
      body.setPadding(0, dp(3), 0, 0);
      box.addView(body);
      if (!user && m.has("source"))
        box.addView(
            button(
                "Read reference",
                () -> {
                  StringBuilder details = new StringBuilder(m.optString("sourceText"));
                  if (!m.optString("diagram").isEmpty())
                    details.append("\n\n").append(m.optString("diagram"));
                  details.append("\n\nSource: ").append(m.optString("source"));
                  if (!m.optString("reviewed").isEmpty())
                    details.append("\nReviewed ").append(m.optString("reviewed"));
                  alert(m.optString("sourceTitle"), details.toString());
                }));
    }
    scroll.post(() -> scroll.fullScroll(View.FOCUS_DOWN));
  }

  private String prompt(String question, MathLibrary.Hit hit) {
    JSONArray msgs = current.optJSONArray("messages");
    java.util.ArrayList<ConversationPromptBuilder.Message> messages = new java.util.ArrayList<>();
    if (msgs != null) {
      for (int i = 0; i < msgs.length(); i++) {
        JSONObject message = msgs.optJSONObject(i);
        if (message == null) continue;
        String role = message.optString("role");
        if ("user".equals(role)) {
          messages.add(
              new ConversationPromptBuilder.Message(
                  ConversationPromptBuilder.Role.USER, message.optString("body")));
        } else if ("assistant".equals(role)) {
          messages.add(
              new ConversationPromptBuilder.Message(
                  ConversationPromptBuilder.Role.ARK, message.optString("body")));
        }
      }
    }
    ConversationPromptBuilder.Reference reference =
        hit == null ? null : new ConversationPromptBuilder.Reference(hit.text);
    return ConversationPromptBuilder.buildFromStoredMessages(question, messages, reference);
  }

  private void ask() {
    if (busy) return;
    String q = input.getText().toString().trim();
    if (q.isEmpty()) return;
    if (q.length() > 1400) {
      input.setError("Please use 1,400 characters or fewer.");
      return;
    }
    if (!LocalEngine.isReady(this)) {
      alert(
          "Local model required",
          "Complete the local model installation on this phone, then send your question again.");
      return;
    }
    JSONArray msgs = current.optJSONArray("messages");
    if (msgs.length() == 0) {
      try {
        current.put("title", q.substring(0, Math.min(q.length(), 55)));
      } catch (JSONException ignored) {
      }
    }
    msgs.put(obj("role", "user", "body", q));
    save();
    prefs
        .edit()
        .putBoolean("pendingAnswer", true)
        .putString("pendingThreadId", current.optString("id"))
        .putString("pendingQuestion", q)
        .putInt("pendingRecoveryCount", 0)
        .commit();
    input.setText("");
    startGeneration(q, msgs);
  }

  private void recoverPendingAnswer() {
    if (!prefs.getBoolean("pendingAnswer", false) || destroyed) return;
    String threadId = prefs.getString("pendingThreadId", "");
    String question = prefs.getString("pendingQuestion", "");
    int recoveries = prefs.getInt("pendingRecoveryCount", 0);
    if (recoveries >= 1) {
      clearPendingAnswer();
      input.setText(question);
      alert(
          "Answer interrupted",
          "ARK restored your saved conversation. Tap Send to retry the unanswered question.");
      return;
    }
    for (int i = 0; i < threads.length(); i++) {
      JSONObject t = threads.optJSONObject(i);
      if (t != null && threadId.equals(t.optString("id"))) {
        current = t;
        break;
      }
    }
    JSONArray msgs = current.optJSONArray("messages");
    if (msgs == null
        || msgs.length() == 0
        || !"user".equals(msgs.optJSONObject(msgs.length() - 1).optString("role"))
        || !question.equals(msgs.optJSONObject(msgs.length() - 1).optString("body"))) {
      clearPendingAnswer();
      return;
    }
    prefs.edit().putInt("pendingRecoveryCount", recoveries + 1).commit();
    chat();
    startGeneration(question, msgs);
  }

  private void clearPendingAnswer() {
    prefs
        .edit()
        .remove("pendingAnswer")
        .remove("pendingThreadId")
        .remove("pendingQuestion")
        .remove("pendingRecoveryCount")
        .commit();
  }

  private void startGeneration(String q, JSONArray msgs) {
    busy = true;
    long requestToken = ++generationToken;
    startedAt = SystemClock.elapsedRealtime();
    progress = modelLoaded ? "Preparing your answer…" : "Starting the offline model…";
    progressDetail = "Your question and conversation context stay on this device.";
    render();
    WORK.execute(
        () -> {
          try {
            runOnUiThread(
                () -> {
                  if (!destroyed && requestToken == generationToken) {
                    progress = "Checking your installed references…";
                    render();
                  }
                });
            MathLibrary.Hit hit = library.isInstalled() ? library.retrieve(q) : null;
            runOnUiThread(
                () -> {
                  if (!destroyed && requestToken == generationToken) {
                    progress = "Starting local inference…";
                    render();
                  }
                });
            String answer =
                LocalEngine.generate(
                    getApplicationContext(), prompt(q, hit), this::showInferenceProgress);
            if (answer == null || answer.trim().isEmpty())
              throw new IllegalStateException("The model returned an empty answer.");
            JSONObject m = obj("role", "assistant", "body", answer.trim());
            m.put("elapsedMs", SystemClock.elapsedRealtime() - startedAt);
            if (hit != null) {
              m.put("source", hit.source);
              m.put("sourceTitle", hit.title);
              m.put("sourceText", hit.text);
              m.put("diagram", hit.diagram);
              m.put("reviewed", hit.reviewedAt);
            }
            runOnUiThread(
                () -> {
                  if (destroyed || requestToken != generationToken) return;
                  msgs.put(m);
                  save();
                  clearPendingAnswer();
                  busy = false;
                  modelLoaded = true;
                  progress = "Answer complete · generated on this phone";
                  render();
                });
          } catch (Throwable e) {
            runOnUiThread(
                () -> {
                  if (destroyed || requestToken != generationToken) return;
                  if (!appVisible) {
                    busy = false;
                    return;
                  }
                  clearPendingAnswer();
                  busy = false;
                  progress = "Could not complete the answer";
                  render();
                  input.setText(q);
                  alert(
                      "Could not finish the answer",
                      e.getClass().getSimpleName() + ": " + String.valueOf(e.getMessage()));
                });
          }
        });
  }
}
