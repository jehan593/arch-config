const {Gio, GLib, Meta, St} = imports.gi;
const Applet = imports.ui.applet;
const PopupMenu = imports.ui.popupMenu;
const Settings = imports.ui.settings;

const CLIPBOARD = Meta.SelectionType.SELECTION_CLIPBOARD;
const FILE_TYPES = ['x-special/gnome-copied-files', 'text/uri-list'];
const TEXT_TYPES = ['text/plain;charset=utf-8', 'UTF8_STRING', 'text/plain', 'STRING'];

function shorten(value, limit = 50) {
    const chars = Array.from(value.replace(/[\s\p{Cc}]+/gu, ' ').trim());
    return chars.length <= limit ? chars.join('') : chars.slice(0, limit - 1).join('').trimEnd() + '…';
}

function preview(type, bytes, truncated) {
    if (type.startsWith('image/')) {
        // Read dimensions from the header without decoding an image in Cinnamon.
        const data = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
        let width, height;
        if (type === 'image/png' && bytes.length >= 24 && data.getUint32(0) === 0x89504e47) {
            width = data.getUint32(16);
            height = data.getUint32(20);
        } else if (type === 'image/gif' && bytes.length >= 10) {
            width = data.getUint16(6, true);
            height = data.getUint16(8, true);
        } else if (type === 'image/bmp' && bytes.length >= 26) {
            width = data.getInt32(18, true);
            height = Math.abs(data.getInt32(22, true));
        }
        return ['Image', width && height ? width + ' × ' + height + ' px' : 'Dimensions unavailable'];
    }

    const text = new TextDecoder().decode(bytes);
    if (FILE_TYPES.includes(type)) {
        const files = text.split(/\r?\n/).filter(line => line && !/^(#|copy$|cut$)/.test(line));
        if (!files.length) return ['Files', 'Names unavailable'];
        if (files.length === 1 && /^https?:\/\//i.test(files[0])) return ['Link', shorten(files[0])];
        const first = files[0].replace(/\/+$/, '').split('/').pop();
        const name = GLib.uri_unescape_string(first, null) || first;
        const kind = truncated ? 'Files' : files.length === 1 ? 'File' : files.length + ' files';
        return [kind, shorten(name)];
    }

    const line = text.trim();
    if (!line) return ['Text', 'Whitespace only'];
    if (/^https?:\/\/[^\s/]\S*$/i.test(line)) return ['Link', shorten(line)];
    return ['Text', '“' + shorten(line, 48) + '”'];
}

class ClipClear extends Applet.IconApplet {
    constructor(metadata, orientation, height, instanceId) {
        super(orientation, height, instanceId);
        this._icons = metadata.path + '/icons/';
        this._selection = global.display.get_selection();
        this._settings = new Settings.AppletSettings(this, metadata.uuid, instanceId);
        this._settings.bind('show-previews', 'showPreviews', this._previewsChanged);
        this._settings.bind('clear-primary', 'clearPrimary', () => this._primary.setToggleState(this.clearPrimary));

        const menu = this._applet_context_menu;
        this._kind = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._kind.label.set_style('font-size: 0.85em; font-weight: bold; color: #81a1c1;');
        this._detail = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._detail.label.set_style('color: #d8dee9;');
        menu.addMenuItem(this._kind);
        menu.addMenuItem(this._detail);
        menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        const clear = new PopupMenu.PopupIconMenuItem('Clear clipboard', 'edit-clear', St.IconType.SYMBOLIC);
        clear.connect('activate', () => this.on_applet_clicked());
        menu.addMenuItem(clear);
        menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this._previews = new PopupMenu.PopupSwitchMenuItem('Show previews', this.showPreviews);
        this._previews.connect('toggled', (_, enabled) => {
            this.showPreviews = enabled;
            this._previewsChanged();
        });
        menu.addMenuItem(this._previews);
        this._primary = new PopupMenu.PopupSwitchMenuItem('Also clear middle-click selection', this.clearPrimary);
        this._primary.connect('toggled', (_, enabled) => { this.clearPrimary = enabled; });
        menu.addMenuItem(this._primary);

        this._ownerId = this._selection.connect('owner-changed', (_, type) => {
            if (type === CLIPBOARD && !this._clearing) this._refresh();
        });
        this._refresh();
    }

    _previewsChanged() {
        this._previews.setToggleState(this.showPreviews);
        if (this._state === 'full') this._refresh();
    }

    _show(state, kind, detail) {
        if (this._state !== state) {
            this._state = state;
            this.set_applet_icon_path(this._icons + state + '.svg');
        }
        this._kind.setLabel(kind.toUpperCase());
        this._kind.actor.visible = !!kind;
        this._detail.setLabel(detail);
        this.set_applet_tooltip(kind ? kind + '  |  ' + detail : detail);
    }

    _cancelPending() {
        if (this._read) {
            this._read.cancel();
            this._read = null;
        }
        if (this._timer) {
            GLib.source_remove(this._timer);
            this._timer = 0;
        }
    }

    _empty(cleared) {
        if (!cleared) {
            this._show('empty', '', 'Clipboard is empty');
            return;
        }
        this._show('cleared', '', 'Clipboard cleared');
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1500, () => {
            this._timer = 0;
            this._empty(false);
            return GLib.SOURCE_REMOVE;
        });
    }

    _refresh(cleared = false) {
        this._cancelPending();
        const types = this._selection.get_mimetypes(CLIPBOARD);
        if (!types.length) return this._empty(cleared);
        const type = [...FILE_TYPES, ...TEXT_TYPES, 'image/png', 'image/gif', 'image/bmp']
            .find(t => types.includes(t)) || types.find(t => t.startsWith('image/'));
        // Text owners can still advertise an empty string after a clear.
        // When previews are hidden, only check whether a text byte exists.
        const checkOnly = cleared || !this.showPreviews;
        if (checkOnly && !TEXT_TYPES.includes(type)) {
            this._show('full', '', 'Clipboard has content');
            return;
        }
        if (!type) {
            this._show('full', 'Other', 'Preview unavailable');
            return;
        }

        // Cinnamon clears by publishing empty text. Verify that result and
        // discard stale reads if another copy arrives during the transfer.
        let limit = 1024;
        if (checkOnly) limit = 1;
        else if (FILE_TYPES.includes(type)) limit = 65536;
        else if (type.startsWith('image/')) limit = 32;
        const stream = Gio.MemoryOutputStream.new_resizable();
        const request = new Gio.Cancellable();
        this._read = request;
        this._show('full', '', cleared ? 'Clearing clipboard…' : 'Reading clipboard…');
        const failed = () => this._show('full', '', cleared ? 'Could not confirm clear' : 'Preview unavailable');
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 2500, () => {
            this._timer = 0;
            this._cancelPending();
            failed();
            return GLib.SOURCE_REMOVE;
        });
        this._selection.transfer_async(CLIPBOARD, type, limit, stream, request, (selection, result) => {
            if (request.is_cancelled()) return;
            this._read = null;
            this._cancelPending();
            try {
                selection.transfer_finish(result);
                stream.close(null);
                const bytes = stream.steal_as_bytes();
                if (!bytes.get_size()) return this._empty(cleared);
                if (cleared) return failed();
                if (checkOnly) return this._show('full', '', 'Clipboard has content');
                this._show('full', ...preview(type, bytes.get_data(), bytes.get_size() === limit));
            } catch {
                failed();
            }
        });
    }

    on_applet_clicked() {
        const clipboard = St.Clipboard.get_default();
        this._clearing = true;
        try {
            clipboard.set_text(St.ClipboardType.CLIPBOARD, '');
            if (this.clearPrimary) clipboard.set_text(St.ClipboardType.PRIMARY, '');
        } finally {
            this._clearing = false;
        }
        this._refresh(true);
    }

    on_applet_removed_from_panel() {
        this._selection.disconnect(this._ownerId);
        this._cancelPending();
        this._settings.finalize();
    }
}

function main(metadata, orientation, panelHeight, instanceId) {
    return new ClipClear(metadata, orientation, panelHeight, instanceId);
}
