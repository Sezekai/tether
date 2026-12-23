/// What the PC helper sends back, as Dart objects.
library;

T _v<T>(Map m, String k, T fallback) {
  final v = m[k];
  if (v is T) return v;
  if (T == double && v is num) return v.toDouble() as T;
  if (T == int && v is num) return v.toInt() as T;
  return fallback;
}

List<double> _dl(Map m, String k) => ((m[k] as List?) ?? const []).map((e) => (e as num).toDouble()).toList();

class Hello {
  Hello(this.id, this.name, this.version, this.port, this.canPair);
  factory Hello.fromJson(Map m) =>
      Hello(_v(m, 'id', ''), _v(m, 'name', 'PC'), _v(m, 'version', ''), _v(m, 'port', 47821), _v(m, 'canPair', false));
  final String id, name, version;
  final int port;
  final bool canPair;
}

class PairResult {
  PairResult(this.token, this.deviceId, this.pcId, this.pcName, this.macs, this.port, this.version);
  factory PairResult.fromJson(Map m) => PairResult(_v(m, 'token', ''), _v(m, 'deviceId', ''), _v(m, 'pcId', ''),
      _v(m, 'pcName', 'PC'), ((m['macs'] as List?) ?? []).cast<String>(), _v(m, 'port', 47821), _v(m, 'version', ''));
  final String token, deviceId, pcId, pcName, version;
  final List<String> macs;
  final int port;
}

class PcSettings {
  PcSettings(this.raw);
  final Map raw;
  String get pcName => _v(raw, 'pcName', 'PC');
  bool get startWithWindows => _v(raw, 'startWithWindows', true);
  bool get sleepAgainEnabled => _v(raw, 'sleepAgainEnabled', true);
  int get sleepAgainMinutes => _v(raw, 'sleepAgainMinutes', 10);
  List<String> get visibleFolders => ((raw['visibleFolders'] as List?) ?? []).cast<String>();
  List<String> get hiddenFolders => ((raw['hiddenFolders'] as List?) ?? []).cast<String>();
}

class DeviceInfo {
  DeviceInfo.fromJson(Map m)
      : id = _v(m, 'id', ''),
        name = _v(m, 'name', 'Phone'),
        pairedAt = DateTime.fromMillisecondsSinceEpoch(_v(m, 'pairedAt', 0)),
        lastSeen = DateTime.fromMillisecondsSinceEpoch(_v(m, 'lastSeen', 0)),
        lastIp = _v(m, 'lastIp', ''),
        active = _v(m, 'active', false);
  final String id, name, lastIp;
  final DateTime pairedAt, lastSeen;
  final bool active;
}

class PcInfo {
  PcInfo.fromJson(Map m)
      : pcId = _v(m, 'pcId', ''),
        pcName = _v(m, 'pcName', 'PC'),
        version = _v(m, 'version', ''),
        macs = ((m['macs'] as List?) ?? []).cast<String>(),
        user = _v(m, 'user', ''),
        uptime = Duration(milliseconds: _v(m, 'uptimeMs', 0)),
        wokeRemotely = _v(m, 'wokeRemotely', false),
        keepingAwake = _v(m, 'keepingAwake', false),
        keepAwakeReason = _v(m, 'keepAwakeReason', ''),
        sleepAgainInSeconds = _v(m, 'sleepAgainInSeconds', -1),
        devices = ((m['devices'] as List?) ?? []).map((e) => DeviceInfo.fromJson(e as Map)).toList(),
        settings = PcSettings((m['settings'] as Map?) ?? {}),
        root = _v(m, 'root', ''),
        data = _v(m, 'data', ''),
        isLocal = _v(m, 'isLocal', false);
  final String pcId, pcName, version, user, keepAwakeReason, root, data;
  final List<String> macs;
  final Duration uptime;
  final bool wokeRemotely, keepingAwake, isLocal;
  final int sleepAgainInSeconds;
  final List<DeviceInfo> devices;
  final PcSettings settings;
}

class Launch {
  Launch.fromJson(Map m)
      : elapsed = Duration(milliseconds: _v(m, 'elapsedMs', 0)),
        expected = Duration(milliseconds: _v(m, 'expectedMs', 0)),
        step = _v(m, 'step', ''),
        pct = _v(m, 'pct', 0),
        message = _v(m, 'message', ''),
        failed = _v(m, 'failed', false);
  final Duration elapsed, expected;
  final String step, message;
  final int pct;
  final bool failed;
  bool get done => step == 'Ready' || step == 'Failed';
}

class AppInfo {
  AppInfo.fromJson(Map m)
      : id = _v(m, 'id', ''),
        name = _v(m, 'name', ''),
        path = _v(m, 'path', ''),
        args = _v(m, 'args', ''),
        exe = _v(m, 'exe', ''),
        readiness = _v(m, 'readiness', 'window'),
        port = _v(m, 'port', 0),
        keepAwake = _v(m, 'keepAwake', 'connected'),
        autoCloseMinutes = _v(m, 'autoCloseMinutes', 0),
        order = _v(m, 'order', 0),
        state = _v(m, 'state', 'closed'),
        pids = ((m['pids'] as List?) ?? []).cast<int>(),
        cpu = _v(m, 'cpuPct', 0.0),
        ramMb = _v(m, 'ramMb', 0.0),
        openedByTether = _v(m, 'openedByTether', false),
        connections = _v(m, 'connections', 0),
        idleMinutes = _v(m, 'idleMinutes', 0.0),
        launch = m['launch'] is Map ? Launch.fromJson(m['launch'] as Map) : null,
        closeMessage = _v(m, 'closeMessage', ''),
        exeFound = _v(m, 'exeFound', true);
  final String id, name, path, args, exe, readiness, keepAwake, state, closeMessage;
  final int port, autoCloseMinutes, order, connections;
  final List<int> pids;
  final double cpu, ramMb, idleMinutes;
  final bool openedByTether, exeFound;
  final Launch? launch;

  bool get isOpen => state == 'ready' || state == 'running' || state == 'closing';
  bool get busy => state == 'opening' || state == 'closing';

  String get stateLabel => switch (state) {
        'opening' => 'Opening',
        'ready' => 'Open',
        'running' => 'Starting up',
        'closing' => 'Closing',
        _ => 'Closed',
      };
}

/// One app's (or Tether's own, id "tether") version, its newest release, and the update in progress.
class UpdateInfo {
  UpdateInfo.fromJson(Map m)
      : id = _v(m, 'id', ''),
        name = _v(m, 'name', ''),
        supported = _v(m, 'supported', false),
        reason = _v(m, 'reason', ''),
        installed = _v(m, 'installed', ''),
        latest = _v(m, 'latest', ''),
        available = _v(m, 'available', false),
        size = _v(m, 'size', 0),
        notes = _v(m, 'notes', ''),
        page = _v(m, 'page', ''),
        checkedAt = _v(m, 'checkedAt', 0),
        checkError = _v(m, 'checkError', ''),
        phase = _v(m, 'phase', 'idle'),
        step = _v(m, 'step', ''),
        received = _v(m, 'received', 0),
        total = _v(m, 'total', 0),
        elapsed = Duration(milliseconds: _v(m, 'elapsedMs', 0)),
        leftMs = _v(m, 'leftMs', -1),
        bytesPerSec = _v(m, 'bytesPerSec', 0.0),
        message = _v(m, 'message', ''),
        running = _v(m, 'running', false),
        canQuit = _v(m, 'canQuit', false);
  final String id, name, reason, installed, latest, notes, page, checkError, phase, step, message;
  final bool supported, available, running, canQuit;
  final int size, checkedAt, received, total, leftMs;
  final Duration elapsed;
  final double bytesPerSec;

  static const selfId = 'tether';
  bool get busy => phase == 'downloading' || phase == 'checking' || phase == 'closing' || phase == 'installing';
  bool get finished => phase == 'done' || phase == 'failed';
  bool get failed => phase == 'failed';
  double? get fraction => phase == 'downloading' && total > 0 ? (received / total).clamp(0.0, 1.0) : null;
  Duration? get left => leftMs < 0 ? null : Duration(milliseconds: leftMs);
  bool get canStop => phase == 'downloading' || phase == 'checking';
}

class StartMenuItem {
  StartMenuItem.fromJson(Map m)
      : name = _v(m, 'name', ''),
        path = _v(m, 'path', ''),
        target = _v(m, 'target', '');
  final String name, path, target;
}

/// An app Tether found on the PC: new (not in the list yet) or a new place for a listed app whose program has gone.
class FoundApp {
  FoundApp.fromJson(Map m)
      : key = _v(m, 'key', ''),
        name = _v(m, 'name', ''),
        path = _v(m, 'path', ''),
        exe = _v(m, 'exe', ''),
        folder = _v(m, 'folder', ''),
        version = _v(m, 'version', ''),
        repo = _v(m, 'repo', ''),
        kind = _v(m, 'kind', 'new'),
        appId = _v(m, 'appId', ''),
        appName = _v(m, 'appName', '');
  final String key, name, path, exe, folder, version, repo, kind, appId, appName;
  bool get moved => kind == 'moved';
}

class FoundList {
  FoundList.fromJson(Map m)
      : items = ((m['items'] as List?) ?? []).map((e) => FoundApp.fromJson(e as Map)).toList(),
        scanning = _v(m, 'scanning', false),
        scannedAt = _v(m, 'scannedAt', 0),
        folders = ((m['folders'] as List?) ?? []).cast<String>();
  final List<FoundApp> items;
  final bool scanning;
  final int scannedAt;
  final List<String> folders;
}

class GpuInfo {
  GpuInfo.fromJson(Map m)
      : name = _v(m, 'name', 'GPU'),
        load = _v(m, 'load', 0.0),
        memUsedMb = _v(m, 'memUsedMb', 0.0),
        memTotalMb = _v(m, 'memTotalMb', 0.0),
        tempC = _v(m, 'tempC', 0.0);
  final String name;
  final double load, memUsedMb, memTotalMb, tempC;
}

class Battery {
  Battery.fromJson(Map m)
      : hasBattery = _v(m, 'hasBattery', false),
        percent = _v(m, 'percent', 0),
        pluggedIn = _v(m, 'pluggedIn', true),
        charging = _v(m, 'charging', false);
  final bool hasBattery, pluggedIn, charging;
  final int percent;
}

class Drive {
  Drive.fromJson(Map m)
      : name = _v(m, 'name', ''),
        path = _v(m, 'path', ''),
        label = _v(m, 'label', ''),
        free = _v(m, 'free', 0),
        total = _v(m, 'total', 0),
        kind = _v(m, 'kind', 'fixed'),
        ready = _v(m, 'ready', true);
  final String name, path, label, kind;
  final int free, total;
  final bool ready;
  double get usedFraction => total <= 0 ? 0 : (total - free) / total;
}

class SystemInfo {
  SystemInfo.fromJson(Map m)
      : cpuName = _v(m, 'cpuName', 'Processor'),
        cpu = _v(m, 'cpu', 0.0),
        cores = _v(m, 'cores', 0),
        ramUsedMb = _v(m, 'ramUsedMb', 0.0),
        ramTotalMb = _v(m, 'ramTotalMb', 0.0),
        gpu = m['gpu'] is Map ? GpuInfo.fromJson(m['gpu'] as Map) : null,
        diskRead = _v(m, 'diskReadBps', 0.0),
        diskWrite = _v(m, 'diskWriteBps', 0.0),
        diskActive = _v(m, 'diskActivePct', 0.0),
        netDown = _v(m, 'netDownBps', 0.0),
        netUp = _v(m, 'netUpBps', 0.0),
        battery = Battery.fromJson((m['battery'] as Map?) ?? {}),
        uptime = Duration(milliseconds: _v(m, 'uptimeMs', 0)),
        cpuHistory = _dl(m, 'cpuHistory'),
        ramHistory = _dl(m, 'ramHistory'),
        gpuHistory = _dl(m, 'gpuHistory'),
        netDownHistory = _dl(m, 'netDownHistory'),
        netUpHistory = _dl(m, 'netUpHistory'),
        diskHistory = _dl(m, 'diskHistory'),
        drives = ((m['drives'] as List?) ?? []).map((e) => Drive.fromJson(e as Map)).toList();
  final String cpuName;
  final double cpu, ramUsedMb, ramTotalMb, diskRead, diskWrite, diskActive, netDown, netUp;
  final int cores;
  final GpuInfo? gpu;
  final Battery battery;
  final Duration uptime;
  final List<double> cpuHistory, ramHistory, gpuHistory, netDownHistory, netUpHistory, diskHistory;
  final List<Drive> drives;
}

class Proc {
  Proc.fromJson(Map m)
      : pid = _v(m, 'pid', 0),
        name = _v(m, 'name', ''),
        cpu = _v(m, 'cpuPct', 0.0),
        ramMb = _v(m, 'ramMb', 0.0),
        appId = _v(m, 'appId', ''),
        protected = _v(m, 'protected', false),
        path = _v(m, 'path', '');
  final int pid;
  final String name, appId, path;
  final double cpu, ramMb;
  final bool protected;
}

class FileEntry {
  FileEntry(this.name, this.path, this.dir, this.size, this.modified, this.ext);
  factory FileEntry.fromJson(Map m) => FileEntry(_v(m, 'name', ''), _v(m, 'path', ''), _v(m, 'dir', false),
      _v(m, 'size', 0), DateTime.fromMillisecondsSinceEpoch(_v(m, 'modified', 0)), _v(m, 'ext', ''));
  final String name, path, ext;
  final bool dir;
  final int size;
  final DateTime modified;

  static const imageExt = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'avif', 'heic', 'jfif'};
  static const videoExt = {'mp4', 'm4v', 'webm', 'mkv', 'mov', 'avi', 'wmv', 'flv'};
  static const audioExt = {'mp3', 'm4a', 'flac', 'wav', 'ogg', 'opus', 'aac'};
  static const textExt = {'txt', 'md', 'log', 'json', 'csv', 'xml', 'ini', 'yaml', 'yml', 'cfg', 'html', 'css', 'js', 'dart', 'cs', 'py'};
  static const docExt = {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'rtf', 'epub'};
  static const archiveExt = {'zip', 'rar', '7z', 'cbz', 'cbr', 'tar', 'gz'};

  bool get isImage => imageExt.contains(ext);
  bool get isVideo => videoExt.contains(ext);
  bool get isAudio => audioExt.contains(ext);
  bool get isText => textExt.contains(ext);
  bool get isDoc => docExt.contains(ext);
  bool get hasThumb => !dir && (isImage || isVideo || ext == 'pdf' || isDoc);
}

class Folder {
  Folder.fromJson(Map m)
      : path = _v(m, 'path', ''),
        parent = _v(m, 'parent', ''),
        entries = ((m['entries'] as List?) ?? []).map((e) => FileEntry.fromJson(e as Map)).toList(),
        hidden = _v(m, 'hidden', 0);
  final String path, parent;
  final List<FileEntry> entries;
  final int hidden;
}

class Roots {
  Roots.fromJson(Map m)
      : drives = ((m['drives'] as List?) ?? []).map((e) => Drive.fromJson(e as Map)).toList(),
        folders = ((m['folders'] as List?) ?? []).map((e) => FileEntry.fromJson(e as Map)).toList();
  final List<Drive> drives;
  final List<FileEntry> folders;
}

class SearchLine {
  SearchLine.fromJson(Map m)
      : type = _v(m, 'type', ''),
        entry = m['type'] == 'hit'
            ? FileEntry(_v(m, 'name', ''), _v(m, 'path', ''), _v(m, 'dir', false), _v(m, 'size', 0),
                DateTime.fromMillisecondsSinceEpoch(_v(m, 'modified', 0)), _v(m, 'ext', ''))
            : null,
        folders = _v(m, 'folders', 0),
        hits = _v(m, 'hits', 0),
        elapsed = Duration(milliseconds: _v(m, 'elapsedMs', 0)),
        current = _v(m, 'current', ''),
        done = _v(m, 'done', false);
  final String type, current;
  final FileEntry? entry;
  final int folders, hits;
  final Duration elapsed;
  final bool done;
}

class MoveLogEntry {
  MoveLogEntry.fromJson(Map m)
      : id = _v(m, 'id', ''),
        time = DateTime.fromMillisecondsSinceEpoch(_v(m, 'time', 0)),
        kind = _v(m, 'kind', 'move'),
        from = _v(m, 'from', ''),
        to = _v(m, 'to', ''),
        undone = _v(m, 'undone', false);
  final String id, kind, from, to;
  final DateTime time;
  final bool undone;
}

class ClipInfo {
  ClipInfo.fromJson(Map m)
      : kind = _v(m, 'kind', 'empty'),
        text = _v(m, 'text', ''),
        width = _v(m, 'width', 0),
        height = _v(m, 'height', 0),
        changed = _v(m, 'changed', 0);
  final String kind, text;
  final int width, height, changed;
}

class StorageItem {
  StorageItem.fromJson(Map m)
      : what = _v(m, 'what', ''),
        path = _v(m, 'path', ''),
        size = _v(m, 'size', 0),
        canMove = _v(m, 'canMove', false),
        canClear = _v(m, 'canClear', false);
  final String what, path;
  final int size;
  final bool canMove, canClear;
}

class Result {
  Result(this.ok, this.message);
  factory Result.fromJson(Map m) => Result(_v(m, 'ok', false), _v(m, 'message', ''));
  final bool ok;
  final String message;
}
