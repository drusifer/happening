#include "linux_dock_window_manager_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk/gdkx.h>
#include <gtk/gtk.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>

#define CHANNEL_NAME "linux_dock_window_manager"

struct _LinuxDockWindowManagerPlugin {
  GObject parent_instance;
  FlMethodChannel* channel;
  GtkWindow* window;
};

typedef struct _LinuxDockWindowManagerPlugin LinuxDockWindowManagerPlugin;
typedef struct {
  GObjectClass parent_class;
} LinuxDockWindowManagerPluginClass;

G_DEFINE_TYPE(LinuxDockWindowManagerPlugin,
              linux_dock_window_manager_plugin,
              G_TYPE_OBJECT)

static void linux_dock_window_manager_plugin_dispose(GObject* object) {
  LinuxDockWindowManagerPlugin* self =
      (LinuxDockWindowManagerPlugin*)object;
  g_clear_object(&self->channel);
  G_OBJECT_CLASS(linux_dock_window_manager_plugin_parent_class)
      ->dispose(object);
}

static void linux_dock_window_manager_plugin_class_init(
    LinuxDockWindowManagerPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = linux_dock_window_manager_plugin_dispose;
}

static void linux_dock_window_manager_plugin_init(
    LinuxDockWindowManagerPlugin* self) {}

// Sets _NET_WM_STRUT_PARTIAL and _NET_WM_STRUT for a full-width top strip.
// Uses the geometry of the monitor the window is on so struts are scoped to
// that monitor only (not accidentally applied to every display).
static void set_strut(Display* display, Window xid, GdkWindow* gdk_window,
                      int height) {
  GdkDisplay* gdk_display = gdk_window_get_display(gdk_window);
  GdkMonitor* monitor =
      gdk_display_get_monitor_at_window(gdk_display, gdk_window);
  if (monitor == nullptr) {
    monitor = gdk_display_get_primary_monitor(gdk_display);
  }
  if (monitor == nullptr && gdk_display_get_n_monitors(gdk_display) > 0) {
    monitor = gdk_display_get_monitor(gdk_display, 0);
  }
  if (monitor == nullptr) {
    return;
  }

  GdkRectangle geom;
  gdk_monitor_get_geometry(monitor, &geom);
  int scale = gdk_monitor_get_scale_factor(monitor);

  // Strut x-ranges are inclusive physical pixels, so the monitor's exact range
  // is [geom.x * scale, (geom.x + geom.width) * scale - 1]. Even with that
  // exact range, mutter under XWayland scaling was observed to push the
  // right-hand neighbour's work area in by one logical px (DP-1 reported
  // x=1921 next to a docked 1920-wide eDP-1; likely its physical-to-logical
  // rounding). Inset the end by one logical px so we never touch the
  // neighbour; the cost is one unreserved column at our own right edge.
  int x_start = geom.x * scale;
  int x_end = (geom.x + geom.width) * scale - 1 - scale;

  // _NET_WM_STRUT_PARTIAL: left, right, top, bottom,
  //   left_start, left_end, right_start, right_end,
  //   top_start, top_end, bottom_start, bottom_end
  long strut12[12] = {
      0, 0, height, 0,
      0, 0, 0,      0,
      x_start, x_end, 0, 0};
  Atom partial = XInternAtom(display, "_NET_WM_STRUT_PARTIAL", False);
  XChangeProperty(display, xid, partial, XA_CARDINAL, 32, PropModeReplace,
                  (unsigned char*)strut12, 12);

  // Legacy _NET_WM_STRUT for older window managers.
  long strut4[4] = {0, 0, height, 0};
  Atom strut_atom = XInternAtom(display, "_NET_WM_STRUT", False);
  XChangeProperty(display, xid, strut_atom, XA_CARDINAL, 32, PropModeReplace,
                  (unsigned char*)strut4, 4);

  XFlush(display);
}

// Removes _NET_WM_STRUT_PARTIAL and _NET_WM_STRUT.
static void clear_strut(Display* display, Window xid) {
  Atom partial = XInternAtom(display, "_NET_WM_STRUT_PARTIAL", False);
  XDeleteProperty(display, xid, partial);

  Atom strut_atom = XInternAtom(display, "_NET_WM_STRUT", False);
  XDeleteProperty(display, xid, strut_atom);

  XFlush(display);
}

// Safely resolves the underlying Xlib Display* only when the active GDK
// display is genuinely an X11 display. Calling gdk_x11_get_default_xdisplay()
// on a Wayland GdkDisplay returns an invalid non-null pointer because GTK3's
// gdk_x11_display_get_xdisplay only checks GDK_IS_DISPLAY.
static Display* get_x11_display() {
  GdkDisplay* gdk_display = gdk_display_get_default();
  if (gdk_display == nullptr || !GDK_IS_X11_DISPLAY(gdk_display)) {
    return nullptr;
  }
  return gdk_x11_display_get_xdisplay(gdk_display);
}

static void method_call_cb(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data) {
  LinuxDockWindowManagerPlugin* self =
      (LinuxDockWindowManagerPlugin*)user_data;
  const gchar* method = fl_method_call_get_name(method_call);

  if (strcmp(method, "isDockable") == 0) {
    Display* display = get_x11_display();
    g_autoptr(FlValue) result = fl_value_new_bool(display != nullptr);
    fl_method_call_respond_success(method_call, result, nullptr);
    return;
  }

  if (strcmp(method, "dock") == 0) {
    Display* display = get_x11_display();
    if (display == nullptr) {
      // Wayland — no-op.
      fl_method_call_respond_success(method_call, nullptr, nullptr);
      return;
    }

    FlValue* args = fl_method_call_get_args(method_call);
    if (fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
      fl_method_call_respond_error(method_call, "INVALID_ARGS",
                                   "Expected map", nullptr, nullptr);
      return;
    }
    FlValue* height_val = fl_value_lookup_string(args, "height");
    if (height_val == nullptr ||
        fl_value_get_type(height_val) != FL_VALUE_TYPE_INT) {
      fl_method_call_respond_error(method_call, "INVALID_ARGS",
                                   "Missing height", nullptr, nullptr);
      return;
    }
    int height = (int)fl_value_get_int(height_val);

    GdkWindow* gdk_window =
        gtk_widget_get_window(GTK_WIDGET(self->window));
    if (gdk_window == nullptr || !GDK_IS_X11_WINDOW(gdk_window)) {
      fl_method_call_respond_success(method_call, nullptr, nullptr);
      return;
    }

    Window xid = gdk_x11_window_get_xid(gdk_window);
    set_strut(display, xid, gdk_window, height);
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  if (strcmp(method, "undock") == 0) {
    Display* display = get_x11_display();
    if (display == nullptr) {
      // Wayland — no-op.
      fl_method_call_respond_success(method_call, nullptr, nullptr);
      return;
    }

    GdkWindow* gdk_window =
        gtk_widget_get_window(GTK_WIDGET(self->window));
    if (gdk_window == nullptr || !GDK_IS_X11_WINDOW(gdk_window)) {
      fl_method_call_respond_success(method_call, nullptr, nullptr);
      return;
    }

    Window xid = gdk_x11_window_get_xid(gdk_window);
    clear_strut(display, xid);
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }

  fl_method_call_respond_not_implemented(method_call, nullptr);
}

void linux_dock_window_manager_plugin_register_with_registrar(
    FlPluginRegistrar* registrar, GtkWindow* window) {
  LinuxDockWindowManagerPlugin* plugin =
      (LinuxDockWindowManagerPlugin*)g_object_new(
          linux_dock_window_manager_plugin_get_type(), nullptr);
  plugin->window = window;

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  plugin->channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), CHANNEL_NAME,
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      plugin->channel, method_call_cb, g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}
