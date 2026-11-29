#!/usr/bin/env python3
# This file is part of VANTYX-SOLUS-47.
# SPDX-License-Identifier: MIT — same license as the kit (see LICENSE).

"""VANTYX Control — GTK3 control panel for the VANTYX-SOLUS-47 transformation kit.

This is a thin, safe graphical front-end around the kit's bash engine
(`engine/vantyx`).  It never implements transformation logic itself: every
button shells out to the engine and streams its stdout/stderr into a read-only
console view.

Usage
-----
    python3 gui/vantyx-gui.py

Requirements
------------
    python3-gobject  (GTK 3 bindings)  —  sudo eopkg it python3-gobject

If python3-gobject is missing the GUI prints instructions to stderr and exits
with code 3 (the CLI in ``engine/vantyx`` remains fully usable on its own).

Privileged actions (apply / validate / restore / uninstall / iso build) are
executed directly when the GUI itself runs as root, otherwise through
``pkexec`` when available.  With neither available the GUI explains the
options and refuses to run anything.

Exit codes
----------
    0  normal exit
    1  unexpected runtime error
    2  kit layout invalid (engine/vantyx not found)
    3  GTK 3 python bindings unavailable
    4  no display detected (DISPLAY / WAYLAND_DISPLAY unset)
"""

import os
import shutil
import subprocess
import sys
import threading


# ---------------------------------------------------------------------------
# GTK 3 import (python3-gobject) with an actionable failure message.
# ---------------------------------------------------------------------------

def _fail_gobject(reason, exc):
    """Explain how to fix a missing python3-gobject and exit with code 3."""
    sys.stderr.write(
        "VANTYX Control: cannot load the GTK 3 python bindings ({0}).\n"
        "  detail: {1}\n"
        "\n"
        "The GUI needs python3-gobject (GTK3 for Python 3).\n"
        "\n"
        "Fix on Solus:\n"
        "    sudo eopkg it python3-gobject\n"
        "\n"
        "Until then you can drive the whole kit from a terminal instead:\n"
        "    bash engine/vantyx --help\n"
        "    bash engine/vantyx doctor\n"
        "    sudo bash engine/vantyx apply\n"
        "\n".format(reason, exc)
    )
    sys.exit(3)


try:
    import gi
except ImportError as exc:  # python3-gobject not installed at all
    _fail_gobject("the 'gi' module is missing", exc)

try:
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk, GLib, Pango  # noqa: E402
except (ImportError, ValueError) as exc:  # typelib missing / wrong version
    _fail_gobject("the GTK 3 typelib could not be loaded", exc)


# ---------------------------------------------------------------------------
# Constants.
# ---------------------------------------------------------------------------

APP_NAME = "VANTYX Control"
HEADER_TEXT = "VANTYX LINUX 47 (Solus Edition)"
SUBTITLE_TEXT = "VANTYX Control — graphical front-end for the transformation engine"

# KIT_DIR is the parent of the gui/ directory this script lives in.
KIT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGINE_PATH = os.path.join(KIT_DIR, "engine", "vantyx")
VERSION_FILE = os.path.join(KIT_DIR, "VERSION")

# The eight engine modules, in engine order. The GNOME module is the
# primary line (VANTYX_DESKTOP=gnome is the engine default since
# 2026-11-27): it pre-flights the system, installs GNOME 49 on an Xfce
# Solus, makes GDM the default login and applies the VANTYX dconf
# defaults + the curated extensions (Blur My Shell, Vitals, Dash to
# Dock). The xfce "desktop" module stays selectable for the classic
# Xfce flavor.
MODULES = ("assets", "desktop", "gnome", "apps", "plymouth", "grub",
           "branding", "lightdm")

MODULE_DESCRIPTIONS = {
    "assets": "visual assets: themes, wallpapers, cursors, icons, plymouth",
    "desktop": "Xfce desktop: dock, menu, window manager, terminal",
    "gnome": "GNOME 49: install, GDM login, dconf defaults, extensions",
    "apps": "application branding: VANTYX names + icons",
    "plymouth": "boot splash: theme activation + integration",
    "grub": "GRUB bootloader theme",
    "branding": "system identity: os-release, issue, motd, welcome",
    "lightdm": "login screen: greeter theme, wallpaper, fonts",
}

# Desktop flavor passed to the engine as --desktop (the engine default
# is gnome; xfce keeps the original transformation).
FLAVORS = ("gnome", "xfce")
FLAVOR_LABELS = {
    "gnome": "GNOME 49 (primary line — GDM login, extensions)",
    "xfce": "Xfce (the original transformation)",
}

# VANTYX dark palette.
VANTYX_CSS = """
window, dialog, messagedialog {
    background-color: #090A0D;
    color: #F4F5F7;
}

.header {
    color: #77A9FF;
    font-size: 16px;
    font-weight: bold;
}
.subtitle {
    color: #B9BEC8;
    font-size: 11px;
}
.section-label {
    color: #B9BEC8;
    font-size: 11px;
    font-weight: bold;
}
.dim { color: #B9BEC8; }
.caption {
    color: #B9BEC8;
    font-size: 11px;
}
.footer {
    color: #B9BEC8;
    font-size: 11px;
}

button {
    background-color: #14161B;
    background-image: none;
    color: #F4F5F7;
    border: 1px solid #2A2F3A;
    border-radius: 7px;
    padding: 7px 12px;
    box-shadow: none;
}
button:hover {
    background-color: #1B2029;
    border-color: #3A4150;
}
button:active {
    background-color: #222834;
}
button:disabled {
    background-color: #101218;
    color: #5A5F69;
    border-color: #1E222B;
}
button.action-primary {
    background-color: #77A9FF;
    border-color: #77A9FF;
    color: #090A0D;
    font-weight: bold;
}
button.action-primary:hover {
    background-color: #8FB9FF;
    border-color: #8FB9FF;
}
button.action-primary:active {
    background-color: #5F90E6;
}
button.action-primary:disabled {
    background-color: #3E5474;
    border-color: #3E5474;
    color: #0A0C10;
}
button.action-warn {
    color: #FFC777;
    border-color: #55431D;
}
button.action-warn:hover {
    background-color: #241D0F;
    border-color: #6E5626;
}
button.action-danger {
    color: #FF8080;
    border-color: #55262A;
}
button.action-danger:hover {
    background-color: #251317;
    border-color: #743237;
}

checkbutton {
    color: #F4F5F7;
    padding: 1px 0px;
}
checkbutton:hover {
    color: #FFFFFF;
}

frame {
    border: 1px solid #2A2F3A;
    border-radius: 8px;
}
frame > label {
    color: #B9BEC8;
    font-size: 11px;
    font-weight: bold;
}

textview, textview text {
    background-color: #14161B;
    color: #F4F5F7;
    caret-color: #77A9FF;
    font-family: Monospace;
}
textview text selection {
    background-color: #77A9FF;
    color: #090A0D;
}

scrollbar {
    background-color: #0E1015;
}
scrollbar slider {
    background-color: #2A2F3A;
    border-radius: 4px;
    min-width: 8px;
    min-height: 24px;
}
scrollbar slider:hover {
    background-color: #3A4150;
}

separator {
    background-color: #2A2F3A;
    min-height: 1px;
}
"""


# ---------------------------------------------------------------------------
# Small helpers.
# ---------------------------------------------------------------------------

def read_kit_version(kit_dir):
    """Return the kit version string from <kit>/VERSION ("unknown" on error)."""
    try:
        with open(os.path.join(kit_dir, "VERSION"), "r", encoding="utf-8") as fh:
            value = fh.read().strip()
        return value if value else "unknown"
    except Exception as exc:
        sys.stderr.write(
            "VANTYX Control: could not read {0} ({1}) — using 'unknown'\n".format(
                os.path.join(kit_dir, "VERSION"), exc))
        return "unknown"


def build_css_provider():
    """Build the VANTYX dark Gtk.CssProvider (never raises)."""
    provider = Gtk.CssProvider()
    try:
        provider.load_from_data(VANTYX_CSS.encode("utf-8"))
    except Exception as exc:
        sys.stderr.write(
            "VANTYX Control: could not load the CSS theme ({0}) — "
            "falling back to the default theme\n".format(exc))
    return provider


def describe_root_mode():
    """Human-readable description of how privileged commands will be run."""
    if os.geteuid() == 0:
        return "running as root — privileged commands execute directly"
    if shutil.which("pkexec") is not None:
        return "not root — privileged commands will go through pkexec (password prompt may appear)"
    return ("not root and pkexec is missing — install polkit "
            "(sudo eopkg it polkit) or use the CLI with sudo")


def build_rooted_command(engine_path, args, needs_root):
    """Build the final argv for an engine invocation.

    Root strategy (in order):
      (a) already root          -> plain ``bash <engine> ...``
      (b) pkexec available      -> ``pkexec bash <engine> ...``
      (c) neither               -> no command; a help text is returned instead.

    Returns (command, None) on success or (None, help_text) when root
    privileges cannot be obtained.
    """
    if not needs_root or os.geteuid() == 0:
        return ["bash", engine_path] + list(args), None

    if shutil.which("pkexec") is not None:
        # The engine is a pure CLI, so pkexec's stripped environment is fine.
        return ["pkexec", "bash", engine_path] + list(args), None

    cli_equivalent = "sudo bash {0} {1}".format(engine_path, " ".join(args))
    help_text = (
        "This action modifies the system and needs root privileges, but no "
        "privilege helper was found (pkexec is missing).\n\n"
        "Either install polkit and retry:\n"
        "    sudo eopkg it polkit\n\n"
        "or run the equivalent command from a terminal:\n"
        "    {0}\n\n"
        "You can also re-launch the GUI itself as root:\n"
        "    sudo python3 {1}/gui/vantyx-gui.py".format(
            cli_equivalent, os.path.dirname(os.path.dirname(engine_path)))
    )
    return None, help_text


def _fatal_dialog(short_text, message):
    """Show a standalone error dialog (used before the main window exists)."""
    try:
        dialog = Gtk.MessageDialog(
            transient_for=None,
            modal=True,
            message_type=Gtk.MessageType.ERROR,
            buttons=Gtk.ButtonsType.OK,
        )
        dialog.set_title(APP_NAME)
        dialog.props.text = short_text
        dialog.props.secondary_text = message
        dialog.run()
        dialog.destroy()
    except Exception as exc:
        # The message has already been printed to stderr; a broken dialog
        # must never mask the original error.
        sys.stderr.write(
            "VANTYX Control: could not display the startup error dialog "
            "({0})\n".format(exc))


# ---------------------------------------------------------------------------
# The GUI.
# ---------------------------------------------------------------------------

class VantyxGui(Gtk.Window):
    """Main VANTYX Control window: action buttons + streaming console."""

    def __init__(self, kit_dir):
        super().__init__(title=APP_NAME)

        self._kit_dir = kit_dir
        self._engine_path = os.path.join(kit_dir, "engine", "vantyx")
        self._kit_version = read_kit_version(kit_dir)
        self._root_mode_text = describe_root_mode()

        self._busy = False                 # guard: only one command at a time
        self._proc = None                  # the running subprocess (or None)
        self._action_buttons = []          # buttons disabled while busy
        self._module_checks = {}           # module name -> Gtk.CheckButton

        self._footer_idle_text = "VANTYX-SOLUS-47 · kit version {0}".format(
            self._kit_version)

        self._css_provider = build_css_provider()

        self.set_default_size(860, 640)
        self.set_position(Gtk.WindowPosition.CENTER)
        self.get_style_context().add_provider(
            self._css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        self._build_ui()
        self.connect("delete-event", self._on_delete_event)
        self._print_banner()

    # -- UI construction ----------------------------------------------------

    def _build_ui(self):
        """Assemble the whole widget tree."""
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        outer.set_border_width(14)
        self.add(outer)

        # Header.
        header = Gtk.Label(label=HEADER_TEXT)
        header.get_style_context().add_class("header")
        header.set_halign(Gtk.Align.START)
        outer.pack_start(header, False, False, 0)

        subtitle = Gtk.Label(label=SUBTITLE_TEXT)
        subtitle.get_style_context().add_class("subtitle")
        subtitle.set_halign(Gtk.Align.START)
        outer.pack_start(subtitle, False, False, 0)

        # Body: left action column + right console.
        body = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        outer.pack_start(body, True, True, 6)

        body.pack_start(self._build_left_column(), False, True, 0)
        body.pack_start(self._build_console(), True, True, 0)

        # Footer.
        separator = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
        outer.pack_start(separator, False, False, 2)

        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        outer.pack_start(footer, False, False, 0)

        self._footer_label = Gtk.Label(label=self._footer_idle_text)
        self._footer_label.get_style_context().add_class("footer")
        self._footer_label.set_halign(Gtk.Align.START)
        footer.pack_start(self._footer_label, False, False, 0)

        engine_label = Gtk.Label(label=self._engine_path)
        engine_label.get_style_context().add_class("footer")
        engine_label.set_halign(Gtk.Align.END)
        engine_label.set_ellipsize(Pango.EllipsizeMode.END)
        footer.pack_end(engine_label, False, False, 0)

    def _build_left_column(self):
        """Build the left column: action buttons and the Modules frame."""
        left_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=7)

        section = Gtk.Label(label="ACTIONS")
        section.get_style_context().add_class("section-label")
        section.set_halign(Gtk.Align.START)
        left_box.pack_start(section, False, False, 2)

        buttons = (
            ("Diagnose system", None,
             "Probe this system and print environment facts (safe, no root).",
             self.on_diagnose),
            ("Transform this system", "action-primary",
             "Apply the VANTYX LINUX 47 transformation with the selected "
             "modules (root, full backup taken first).",
             self.on_transform),
            ("Validate installation", None,
             "Verify that the installed VANTYX state is consistent (root).",
             self.on_validate),
            ("Show status", None,
             "Print the installed-state summary (safe, no root).",
             self.on_status),
            ("View report", None,
             "Show the last transformation report (safe, no root).",
             self.on_report),
            ("View logs", None,
             "Show the tail of the last engine log (safe, no root).",
             self.on_logs),
            ("Restore (roll back)", "action-warn",
             "Roll the system back to the latest backup (root, asks for "
             "confirmation; backups are kept).",
             self.on_restore),
            ("Uninstall everything", "action-danger",
             "Remove the complete transformation and clean up (root, asks "
             "for confirmation).",
             self.on_uninstall),
            ("Build VANTYX ISO", None,
             "Download and remaster the VANTYX ISO (root, long-running).",
             self.on_iso_build),
            ("Verify an ISO", None,
             "Pick an .iso file and validate it (safe, no root).",
             self.on_iso_verify),
        )
        for label, css_class, tooltip, handler in buttons:
            left_box.pack_start(
                self._make_button(label, css_class, tooltip, handler),
                False, False, 0)

        # Modules frame.
        modules_frame = Gtk.Frame(label="Modules")
        left_box.pack_start(modules_frame, False, False, 8)

        modules_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        modules_box.set_border_width(10)
        modules_frame.add(modules_box)

        # Flavor selector: drives the engine's --desktop argument (gnome
        # is the primary line; the engine picks the default module set
        # per flavor when every module stays checked).
        self._flavor_combo = Gtk.ComboBoxText()
        for flavor in FLAVORS:
            self._flavor_combo.append_text(FLAVOR_LABELS[flavor])
        self._flavor_combo.set_active(0)
        self._flavor_combo.set_tooltip_text(
            "Desktop flavor: GNOME installs GNOME 49 and makes GDM the "
            "default login; Xfce keeps the original transformation")
        modules_box.pack_start(self._flavor_combo, False, False, 4)

        for name in MODULES:
            label = name if name not in MODULE_DESCRIPTIONS \
                else "{0} — {1}".format(name, MODULE_DESCRIPTIONS[name])
            check = Gtk.CheckButton.new_with_label(label)
            check.set_active(True)
            check.set_tooltip_text(
                "Include the '{0}' module in the transformation".format(name))
            check.connect("toggled", self._on_module_toggled)
            self._module_checks[name] = check
            modules_box.pack_start(check, False, False, 0)

        self._modules_caption = Gtk.Label(label="")
        self._modules_caption.get_style_context().add_class("caption")
        self._modules_caption.set_halign(Gtk.Align.START)
        self._modules_caption.set_xalign(0.0)
        self._modules_caption.set_line_wrap(True)
        modules_box.pack_start(self._modules_caption, False, False, 6)
        self._update_modules_caption()

        # Wrap the column in a scrolled window so it survives small heights.
        scrolled = Gtk.ScrolledWindow()
        scrolled.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scrolled.set_shadow_type(Gtk.ShadowType.NONE)
        scrolled.set_size_request(280, -1)
        scrolled.add(left_box)
        return scrolled

    def _make_button(self, label, css_class, tooltip, handler):
        """Create one action button, register it for busy-disabling."""
        button = Gtk.Button.new_with_label(label)
        if css_class:
            button.get_style_context().add_class(css_class)
        button.set_tooltip_text(tooltip)
        button.set_hexpand(True)
        button.connect("clicked", handler)
        self._action_buttons.append(button)
        return button

    def _build_console(self):
        """Build the right column: read-only monospace console."""
        console_frame = Gtk.Frame(label="Console output")

        scrolled = Gtk.ScrolledWindow()
        scrolled.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scrolled.set_shadow_type(Gtk.ShadowType.NONE)
        console_frame.add(scrolled)

        self._console_view = Gtk.TextView()
        self._console_view.set_editable(False)
        self._console_view.set_cursor_visible(True)
        self._console_view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self._console_view.set_monospace(True)
        self._console_view.modify_font(Pango.FontDescription("Monospace 10"))
        self._console_view.set_left_margin(10)
        self._console_view.set_right_margin(10)
        self._console_view.set_top_margin(8)
        self._console_view.set_bottom_margin(8)
        scrolled.add(self._console_view)

        self._console_buffer = self._console_view.get_buffer()
        self._console_buffer.create_tag("cmd", foreground="#77A9FF")
        self._console_buffer.create_tag("ok", foreground="#8FD694")
        self._console_buffer.create_tag("err", foreground="#FF7A7A")
        self._console_buffer.create_tag("dim", foreground="#B9BEC8")

        return console_frame

    def _print_banner(self):
        """Print the startup banner into the console."""
        self._append_console(
            "VANTYX Control — graphical console for the VANTYX-SOLUS-47 kit\n",
            "cmd")
        self._append_console(
            "kit version : {0}\n".format(self._kit_version), "dim")
        self._append_console(
            "kit path    : {0}\n".format(self._kit_dir), "dim")
        self._append_console(
            "engine      : {0}\n".format(self._engine_path), "dim")
        self._append_console(
            "privileges  : {0}\n".format(self._root_mode_text), "dim")
        self._append_console(
            "hint        : pick an action on the left; output streams here.\n"
            "             'Diagnose system' is safe and needs no root.\n",
            "dim")

    # -- Console helpers (main thread only) ----------------------------------

    def _append_console(self, text, tag=None):
        """Append a line to the console buffer; safe to call via GLib.idle_add.

        Must run on the GTK main thread (never from a worker thread).
        Returns GLib.SOURCE_REMOVE so it can be used as an idle callback.
        """
        try:
            if text and not text.endswith("\n"):
                text += "\n"
            end = self._console_buffer.get_end_iter()
            if tag is None:
                self._console_buffer.insert(end, text)
            else:
                self._console_buffer.insert_with_tags_by_name(end, text, tag)
            self._console_view.scroll_mark_onscreen(
                self._console_buffer.get_insert())
        except Exception as exc:
            sys.stderr.write(
                "VANTYX Control: console append failed ({0})\n".format(exc))
        return GLib.SOURCE_REMOVE

    def _style_widget(self, widget):
        """Apply the VANTYX theme to a widget (dialogs need it explicitly)."""
        try:
            widget.get_style_context().add_provider(
                self._css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        except Exception as exc:
            sys.stderr.write(
                "VANTYX Control: could not style a widget ({0})\n".format(exc))

    # -- Dialog helpers -------------------------------------------------------

    def _show_error_dialog(self, short_text, message):
        """Show a modal error dialog with plain-text details."""
        dialog = Gtk.MessageDialog(
            transient_for=self,
            modal=True,
            message_type=Gtk.MessageType.ERROR,
            buttons=Gtk.ButtonsType.OK,
        )
        dialog.set_title(APP_NAME)
        dialog.props.text = short_text
        dialog.props.secondary_text = message
        self._style_widget(dialog)
        dialog.run()
        dialog.destroy()

    def _confirm_dialog(self, title, markup, secondary_text, ok_label,
                        ok_css_class, message_type):
        """Ask the user for confirmation; return True when confirmed."""
        dialog = Gtk.MessageDialog(
            transient_for=self,
            modal=True,
            message_type=message_type,
            buttons=Gtk.ButtonsType.NONE,
        )
        dialog.set_title(title)
        dialog.set_markup(markup)
        dialog.format_secondary_text(secondary_text)
        dialog.add_button("_Cancel", Gtk.ResponseType.CANCEL)
        ok_button = dialog.add_button(ok_label, Gtk.ResponseType.OK)
        if ok_css_class:
            ok_button.get_style_context().add_class(ok_css_class)
        dialog.set_default_response(Gtk.ResponseType.CANCEL)
        self._style_widget(dialog)
        response = dialog.run()
        dialog.destroy()
        return response == Gtk.ResponseType.OK

    # -- Command execution -----------------------------------------------------

    def _run_engine(self, title, args, needs_root=False, note=None):
        """Resolve, launch and stream one engine command.

        ``args`` is the argument list for ``engine/vantyx`` (without the
        engine path itself).  ``note`` is an extra console line printed
        before the output (e.g. for long-running actions).
        """
        if self._busy:
            # The buttons are disabled while busy, but guard anyway.
            self._append_console(
                "[VANTYX] another command is already running — please wait "
                "for it to finish.\n", "dim")
            return

        if not os.path.isfile(self._engine_path):
            self._show_error_dialog(
                "Engine not found",
                "The engine script could not be found:\n{0}\n\nThe kit "
                "layout looks broken; re-extract VANTYX-SOLUS-47 and try "
                "again.".format(self._engine_path))
            return

        command, problem = build_rooted_command(self._engine_path, args, needs_root)
        if command is None:
            self._show_error_dialog("Root privileges required", problem)
            self._append_console("[VANTYX] action not started — {0}\n".format(
                "no usable privilege escalation (see dialog)"), "err")
            return

        self._busy = True
        for button in self._action_buttons:
            button.set_sensitive(False)
        self._footer_label.set_text(
            "{0} — running: {1} …".format(self._footer_idle_text, title))

        self._append_console("\n$ {0}\n".format(" ".join(command)), "cmd")
        if note:
            self._append_console(note, "dim")

        worker = threading.Thread(
            target=self._worker, args=(command, title),
            name="vantyx-cmd", daemon=True)
        try:
            worker.start()
        except Exception as exc:
            self._append_console(
                "[VANTYX] could not start the worker thread: {0}\n".format(exc),
                "err")
            self._finish_command(title)

    def _worker(self, command, title):
        """Thread body: run the engine command, stream output, report status.

        This runs OFF the GTK main thread: every UI update is delegated to
        GLib.idle_add (which queues the call on the main thread).
        """
        proc = None
        try:
            proc = subprocess.Popen(
                command,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                stdin=subprocess.DEVNULL,   # keeps the engine non-interactive
                text=True,
                bufsize=1,
            )
            self._proc = proc
        except FileNotFoundError as exc:
            GLib.idle_add(self._append_console,
                          "[VANTYX] launcher not found: {0}\n".format(exc), "err")
            GLib.idle_add(self._finish_command, title)
            return
        except Exception as exc:
            GLib.idle_add(self._append_console,
                          "[VANTYX] could not start the command: {0}\n".format(exc),
                          "err")
            GLib.idle_add(self._finish_command, title)
            return

        try:
            for raw_line in iter(proc.stdout.readline, ""):
                GLib.idle_add(self._append_console, raw_line, None)
        except Exception as exc:
            GLib.idle_add(self._append_console,
                          "[VANTYX] output stream error: {0}\n".format(exc),
                          "err")

        try:
            exit_code = proc.wait()
        except Exception as exc:
            GLib.idle_add(self._append_console,
                          "[VANTYX] could not determine the exit status: {0}\n"
                          .format(exc), "err")
            exit_code = -1

        if exit_code == 0:
            GLib.idle_add(self._append_console,
                          "[VANTYX] {0} completed (exit code 0) — OK\n".format(
                              title), "ok")
        else:
            GLib.idle_add(self._append_console,
                          "[VANTYX] {0} FAILED (exit code {1})\n".format(
                              title, exit_code), "err")

        GLib.idle_add(self._finish_command, title)

    def _finish_command(self, _title):
        """Re-enable the UI after a command finished (main thread)."""
        self._busy = False
        self._proc = None
        for button in self._action_buttons:
            button.set_sensitive(True)
        self._footer_label.set_text(self._footer_idle_text)
        return GLib.SOURCE_REMOVE

    def _terminate_process(self):
        """Terminate the running subprocess (used when quitting mid-run)."""
        proc = self._proc
        if proc is None:
            return
        try:
            proc.terminate()
        except Exception as exc:
            sys.stderr.write(
                "VANTYX Control: could not terminate the running process "
                "({0})\n".format(exc))

    # -- Module selection --------------------------------------------------------

    def _selected_flavor(self):
        """Return the flavor the combo box currently selects."""
        idx = self._flavor_combo.get_active()
        return FLAVORS[idx] if 0 <= idx < len(FLAVORS) else "gnome"

    def _selected_modules(self):
        """Return the list of checked module names, in engine order."""
        return [name for name in MODULES
                if self._module_checks[name].get_active()]

    def _update_modules_caption(self):
        """Show the effective module argument for the apply command."""
        selected = self._selected_modules()
        flavor = self._selected_flavor()
        if len(selected) == len(MODULES):
            text = "apply --desktop {0} → the flavor's default module set".format(
                flavor)
        elif selected:
            text = "apply --desktop {0} --modules {1}".format(
                flavor, ",".join(selected))
        else:
            text = "no modules selected — 'Transform' will refuse to run"
        self._modules_caption.set_text(text)

    def _on_module_toggled(self, _check_button):
        self._update_modules_caption()

    # -- Button handlers -----------------------------------------------------------

    def on_diagnose(self, _button):
        """Diagnose system: safe engine probe with verbose facts."""
        self._run_engine("Diagnose", ["doctor", "--verbose"], needs_root=False)

    def on_transform(self, _button):
        """Transform this system: apply the selected modules (root)."""
        selected = self._selected_modules()
        if not selected:
            self._show_error_dialog(
                "No modules selected",
                "Select at least one module in the Modules list before "
                "running the transformation.")
            return

        # --yes: the GUI is non-interactive (the click itself is the user's
        # confirmation and stdin is /dev/null), so the engine must not wait
        # for a terminal prompt. --desktop selects the flavor.
        args = ["apply", "--yes", "--desktop", self._selected_flavor()]
        if len(selected) != len(MODULES):
            args += ["--modules", ",".join(selected)]

        note = ("Transforming {0} of {1} modules: {2}.\n"
                "A full backup is taken first — use 'Restore (roll back)' "
                "if anything goes wrong.\n"
                "This can take a while; progress streams below.").format(
                    len(selected), len(MODULES), ", ".join(selected))
        self._run_engine("Transform", args, needs_root=True, note=note)

    def on_validate(self, _button):
        """Validate installation (root)."""
        self._run_engine(
            "Validate",
            ["validate", "--desktop", self._selected_flavor()],
            needs_root=True)

    def on_status(self, _button):
        """Show status (safe, no root)."""
        self._run_engine("Status", ["status"], needs_root=False)

    def on_report(self, _button):
        """View report (safe, no root)."""
        self._run_engine("Report", ["report"], needs_root=False)

    def on_logs(self, _button):
        """View logs (safe, no root)."""
        self._run_engine("Logs", ["logs"], needs_root=False)

    def on_restore(self, _button):
        """Restore (roll back) to the latest backup (root, confirmed)."""
        markup = "Roll this system back to the most recent VANTYX backup?"
        secondary = (
            "The engine will revert the transformation to the state saved "
            "in its latest backup.\n\n"
            "Backups are KEPT after the restore, so you can restore again "
            "later or re-apply the transformation.\n"
            "Files you changed since the transformation may be reverted.")
        if not self._confirm_dialog(
                "Confirm restore", markup, secondary, "_Restore",
                "action-warn", Gtk.MessageType.QUESTION):
            self._append_console("[VANTYX] restore cancelled by user.\n", "dim")
            return
        self._run_engine("Restore", ["restore", "latest"], needs_root=True)

    def on_uninstall(self, _button):
        """Uninstall everything (root, confirmed)."""
        markup = "Completely uninstall the VANTYX LINUX 47 transformation?"
        secondary = (
            "This reverts everything the kit installed, removes VANTYX "
            "branding and cleans up the engine state.\n\n"
            "Backups taken during installation remain on disk, but the "
            "transformation itself is gone and cannot be recovered from the "
            "GUI — you would have to run 'Transform this system' again.")
        if not self._confirm_dialog(
                "Confirm uninstall", markup, secondary, "_Uninstall",
                "action-danger", Gtk.MessageType.WARNING):
            self._append_console("[VANTYX] uninstall cancelled by user.\n",
                                 "dim")
            return
        self._run_engine("Uninstall", ["uninstall"], needs_root=True)

    def on_iso_build(self, _button):
        """Build VANTYX ISO (root, long-running)."""
        note = ("This launches the full remaster pipeline: it downloads the "
                "base Solus ISO when it is not cached yet, then builds the "
                "VANTYX ISO from it.\n"
                "Expect a multi-gigabyte download and a long runtime — "
                "progress streams into this console.")
        self._run_engine("Build ISO", ["iso", "build"], needs_root=True,
                         note=note)

    def on_iso_verify(self, _button):
        """Verify an ISO: file chooser, then iso verify (no root)."""
        chooser = Gtk.FileChooserDialog(
            title="Select an ISO image to verify",
            parent=self,
            action=Gtk.FileChooserAction.OPEN,
        )
        chooser.add_button("_Cancel", Gtk.ResponseType.CANCEL)
        chooser.add_button("_Verify", Gtk.ResponseType.OK)
        chooser.set_default_response(Gtk.ResponseType.OK)

        iso_filter = Gtk.FileFilter()
        iso_filter.set_name("ISO images (*.iso)")
        iso_filter.add_pattern("*.iso")
        chooser.add_filter(iso_filter)

        self._style_widget(chooser)
        try:
            response = chooser.run()
            chosen = chooser.get_filename()
        except Exception as exc:
            self._append_console(
                "[VANTYX] file chooser failed: {0}\n".format(exc), "err")
            chooser.destroy()
            return
        chooser.destroy()

        if response != Gtk.ResponseType.OK or not chosen:
            self._append_console("[VANTYX] ISO verification cancelled.\n",
                                 "dim")
            return
        if not os.path.isfile(chosen):
            self._show_error_dialog(
                "File not found",
                "The selected file does not exist:\n{0}".format(chosen))
            return

        self._run_engine("Verify ISO", ["iso", "verify", chosen],
                         needs_root=False)

    # -- Window lifecycle ---------------------------------------------------------

    def _on_delete_event(self, _widget, _event):
        """Ask before quitting while a command is still running."""
        if not self._busy:
            return False  # let GTK destroy the window
        markup = "A VANTYX command is still running."
        secondary = ("Closing the window now terminates the running engine "
                     "process. Quit anyway?")
        if self._confirm_dialog(
                "Command still running", markup, secondary, "_Quit anyway",
                "action-danger", Gtk.MessageType.WARNING):
            self._terminate_process()
            return False
        return True  # keep the window open


# ---------------------------------------------------------------------------
# Entry point.
# ---------------------------------------------------------------------------

def main():
    """Run VANTYX Control; returns the process exit code."""
    have_display = bool(os.environ.get("DISPLAY")
                        or os.environ.get("WAYLAND_DISPLAY"))

    if not os.path.isfile(ENGINE_PATH):
        message = (
            "The engine script was not found where this GUI expects it:\n"
            "    {0}\n\n"
            "gui/vantyx-gui.py must live inside the kit's gui/ directory "
            "(kit root: {1}).\n"
            "Re-extract VANTYX-SOLUS-47 or run the engine directly:\n"
            "    bash {0} --help".format(ENGINE_PATH, KIT_DIR))
        sys.stderr.write("VANTYX Control: {0}\n".format(message))
        if have_display:
            _fatal_dialog("Engine not found", message)
        return 2

    if not have_display:
        sys.stderr.write(
            "VANTYX Control: no display detected (DISPLAY and "
            "WAYLAND_DISPLAY are both unset).\n"
            "Start the GUI from a graphical session, or use the CLI:\n"
            "    bash {0} --help\n"
            "    bash {0} doctor\n".format(ENGINE_PATH))
        return 4

    try:
        window = VantyxGui(KIT_DIR)
        window.show_all()
        Gtk.main()
    except KeyboardInterrupt:
        return 0
    except Exception as exc:
        sys.stderr.write(
            "VANTYX Control: fatal error while running the GUI ({0})\n"
            "The CLI remains available: bash {1} --help\n".format(
                exc, ENGINE_PATH))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
