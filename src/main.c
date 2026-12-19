#include "config.h"
#include "log.h"

#include <gtk/gtk.h>
#include <glib-unix.h>

#include <errno.h>
#include <limits.h>
#include <locale.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "nbfc.h"

#define NBFC_WAYBAR_MAX_FANS   256
#define NBFC_WAYBAR_ICON_FILE  DATA_DIR "/tray.ico"

struct FanData {
  GtkScale* slider;
  GtkToggleButton* toggle;
};

static GtkWidget*     NBFC_Waybar_Popup;
static struct FanData NBFC_Waybar_Fans[NBFC_WAYBAR_MAX_FANS];
static char           NBFC_Waybar_PidFilePath[PATH_MAX];
static bool           NBFC_Waybar_ToggleSuppressed;

static void Fan_SliderChanged(GtkRange* range, gpointer user_data) {
  const int   fan = (int) (uintptr_t) user_data;
  const float val = gtk_range_get_value(range);

  NBFC_SetFanSpeed(fan, val, NULL);

  // Deactivating "Auto" emits "toggled", which would re-send the same speed
  // via Fan_ToggleChanged. Suppress: the slider change is the only request.
  NBFC_Waybar_ToggleSuppressed = true;
  gtk_toggle_button_set_active(NBFC_Waybar_Fans[fan].toggle, false);
  NBFC_Waybar_ToggleSuppressed = false;
}

static void Fan_ToggleChanged(GtkToggleButton* button, gpointer user_data) {
  if (NBFC_Waybar_ToggleSuppressed)
    return;

  const int   fan    = (int) (uintptr_t) user_data;
  const bool  active = gtk_toggle_button_get_active(button);
  const float speed  = active ? -1.0f :
    gtk_range_get_value(GTK_RANGE(NBFC_Waybar_Fans[fan].slider));

  NBFC_SetFanSpeed(fan, speed, NULL);
}

static GtkWidget* Fan_CreateControls(int fan_index, float speed, bool auto_mode)
{
  GtkWidget* box;
  GtkWidget* slider;
  GtkWidget* check;
  const gpointer user_data = (gpointer) (uintptr_t) fan_index;

  box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);

  slider = gtk_scale_new_with_range(GTK_ORIENTATION_VERTICAL, 0, 100, 1);
  gtk_range_set_value(GTK_RANGE(slider), speed);
  gtk_scale_set_draw_value(GTK_SCALE(slider), TRUE);
  gtk_scale_set_value_pos(GTK_SCALE(slider), GTK_POS_TOP);
  gtk_widget_set_size_request(slider, 80, 200);

  check = gtk_check_button_new_with_label("Auto");
  gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(check), auto_mode);

  gtk_box_pack_start(GTK_BOX(box), slider, TRUE, TRUE, 0);
  gtk_box_pack_start(GTK_BOX(box), check, FALSE, FALSE, 0);

  g_signal_connect(
      slider,
      "value-changed",
      G_CALLBACK(Fan_SliderChanged),
      user_data
  );

  g_signal_connect(
      check,
      "toggled",
      G_CALLBACK(Fan_ToggleChanged),
      user_data
  );

  NBFC_Waybar_Fans[fan_index].toggle = GTK_TOGGLE_BUTTON(check);
  NBFC_Waybar_Fans[fan_index].slider = GTK_SCALE(slider);

  return box;
}

static GtkWidget* NBFC_Waybar_CreatePopup(void)
{
  GtkWidget* box;
  GtkWidget* window = NULL;
  struct NBFC_ServiceInfo info;
  struct NBFC_Error error;

  if (NBFC_GetServiceStatus(&info, &error) != 0)
    return NULL;

  window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_type_hint(GTK_WINDOW(window), GDK_WINDOW_TYPE_HINT_UTILITY);
  gtk_window_set_decorated(GTK_WINDOW(window), FALSE);
  gtk_window_set_resizable(GTK_WINDOW(window), FALSE);
  gtk_window_set_skip_taskbar_hint(GTK_WINDOW(window), TRUE);
  gtk_window_set_skip_pager_hint(GTK_WINDOW(window), TRUE);
  gtk_window_set_keep_above(GTK_WINDOW(window), TRUE);
  gtk_window_stick(GTK_WINDOW(window));

  box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
  gtk_container_set_border_width(GTK_CONTAINER(box), 10);

  int fan_index = 0;
  for (int i = 0; i < info.fan_count; i++) {
    if (fan_index >= NBFC_WAYBAR_MAX_FANS) {
      WARN("Daemon reports more than %d fans; ignoring the rest", NBFC_WAYBAR_MAX_FANS);
      break;
    }

    gtk_box_pack_start(
        GTK_BOX(box),
        Fan_CreateControls(
            fan_index,
            (float) info.fans[i].requested_speed,
            info.fans[i].auto_mode
        ),
        TRUE, TRUE, 0
    );

    ++fan_index;
  }

  gtk_container_add(GTK_CONTAINER(window), box);

  NBFC_FreeServiceStatus(&info);
  return window;
}

static gboolean NBFC_Waybar_PopupFocusOut(GtkWidget* widget, GdkEventFocus* event, gpointer _data)
{
  if (NBFC_Waybar_Popup != NULL) {
    gtk_widget_destroy(NBFC_Waybar_Popup);
    NBFC_Waybar_Popup = NULL;
  }

  return FALSE;
}

static void NBFC_Waybar_PopupDestroyed(GtkWidget* widget, gpointer _data) {
  NBFC_Waybar_Popup = NULL;
  gtk_main_quit();
}

static gboolean NBFC_Waybar_SignalTerm(gpointer _data) {
  gtk_main_quit();
  return G_SOURCE_REMOVE;
}

static void NBFC_Waybar_PidFile_BuildPath(void) {
  const char* runtime = g_get_user_runtime_dir();

  if (runtime && runtime[0])
    snprintf(NBFC_Waybar_PidFilePath, sizeof(NBFC_Waybar_PidFilePath),
        "%s/nbfc-waybar-popup.pid", runtime);
  else
    snprintf(NBFC_Waybar_PidFilePath, sizeof(NBFC_Waybar_PidFilePath),
        "/tmp/nbfc-waybar-popup-%d.pid", (int) getuid());
}

static pid_t NBFC_Waybar_PidFile_ReadAlive(void) {
  FILE* fh = fopen(NBFC_Waybar_PidFilePath, "r");
  if (! fh)
    return -1;

  int pid = -1;
  if (fscanf(fh, "%d", &pid) != 1)
    pid = -1;
  fclose(fh);

  if (pid <= 0)
    return -1;

  if (kill(pid, 0) == 0 || errno == EPERM)
    return pid;

  return -1;
}

static int NBFC_Waybar_PopupMode(int argc, char** argv) {
  NBFC_Waybar_PidFile_BuildPath();

  const pid_t alive = NBFC_Waybar_PidFile_ReadAlive();
  if (alive != -1) {
    kill(alive, SIGTERM);
    unlink(NBFC_Waybar_PidFilePath);
    return 0;
  }

  FILE* fh = fopen(NBFC_Waybar_PidFilePath, "w");
  if (fh) {
    fprintf(fh, "%d\n", (int) getpid());
    fclose(fh);
  }

  gtk_init(&argc, &argv);

  NBFC_Waybar_Popup = NBFC_Waybar_CreatePopup();
  if (! NBFC_Waybar_Popup) {
    unlink(NBFC_Waybar_PidFilePath);
    return 1;
  }

  g_signal_connect(
      NBFC_Waybar_Popup,
      "focus-out-event",
      G_CALLBACK(NBFC_Waybar_PopupFocusOut),
      NULL
  );

  g_signal_connect(
      NBFC_Waybar_Popup,
      "destroy",
      G_CALLBACK(NBFC_Waybar_PopupDestroyed),
      NULL
  );

  g_unix_signal_add(SIGTERM, NBFC_Waybar_SignalTerm, NULL);

  gtk_widget_show_all(NBFC_Waybar_Popup);
  gtk_widget_grab_focus(NBFC_Waybar_Popup);

  gtk_main();

  unlink(NBFC_Waybar_PidFilePath);
  return 0;
}

static void NBFC_Waybar_JsonEscape(GString* out, const char* s) {
  if (! s)
    return;

  for (const unsigned char* p = (const unsigned char*) s; *p; p++) {
    if (*p == '"' || *p == '\\')
      g_string_append_printf(out, "\\%c", *p);
    else if (*p < 0x20)
      g_string_append_printf(out, "\\u%04X", *p);
    else
      g_string_append_c(out, *p);
  }
}

static void NBFC_Waybar_BarPrint(const char* text, const char* tooltip, const char* css) {
  GString* escaped_text = g_string_new(NULL);
  GString* escaped_tooltip = g_string_new(NULL);

  NBFC_Waybar_JsonEscape(escaped_text, text);
  NBFC_Waybar_JsonEscape(escaped_tooltip, tooltip);

  printf("{\"text\":\"%s\",\"tooltip\":\"%s\",\"class\":\"%s\"}\n",
      escaped_text->str, escaped_tooltip->str, css);

  g_string_free(escaped_text, TRUE);
  g_string_free(escaped_tooltip, TRUE);
}

static int NBFC_Waybar_BarMode(void) {
  struct NBFC_ServiceInfo info;
  struct NBFC_Error error;

  if (NBFC_GetServiceStatus(&info, &error) != 0) {
    NBFC_Waybar_BarPrint("offline", error.message, "offline");
    return 1;
  }

  const char* const old_numeric = setlocale(LC_NUMERIC, "C");

  GString* text = g_string_new(NULL);
  GString* tooltip = g_string_new(NULL);

  bool first = true;
  for (int i = 0; i < info.fan_count; i++) {
    const struct NBFC_FanInfo* fan = &info.fans[i];
    const char* name = fan->name ? fan->name : "?";

    const double requested = fan->requested_speed;
    const double current = fan->current_speed;
    const double temperature = fan->temperature;
    const bool auto_mode = fan->auto_mode;

    char segment[128];
    char tip[192];

    if (auto_mode)
      snprintf(segment, sizeof(segment), "%s auto", name);
    else if (requested >= 0.0)
      snprintf(segment, sizeof(segment), "%s %.0f%%", name, requested);
    else
      snprintf(segment, sizeof(segment), "%s ?", name);

    if (! first) {
      g_string_append_c(text, ' ');
      g_string_append_c(tooltip, '\n');
    }
    first = false;

    snprintf(tip, sizeof(tip), "%s:", name);
    if (temperature >= 0.0)
      g_string_append_printf(tooltip, "%s %.2f °C,", tip, temperature);
    if (current >= 0.0)
      g_string_append_printf(tooltip, " current %.0f%%,", current);
    tooltip = g_string_append(tooltip, auto_mode ? " auto" : " manual");

    g_string_append(text, segment);
  }

  setlocale(LC_NUMERIC, old_numeric);

  NBFC_Waybar_BarPrint(text->str, tooltip->str, "nbfc");

  g_string_free(text, TRUE);
  g_string_free(tooltip, TRUE);
  NBFC_FreeServiceStatus(&info);

  return 0;
}

int main(int argc, char** argv) {
  bool popup = false;

  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--popup") == 0)
      popup = true;
    else if (strcmp(argv[i], "--version") == 0) {
      printf("%s\n", VERSION);
      return 0;
    } else {
      fprintf(stderr, "usage: nbfc-waybar [--popup] [--version]\n");
      return 1;
    }
  }

  if (popup)
    return NBFC_Waybar_PopupMode(argc, argv);

  return NBFC_Waybar_BarMode();
}