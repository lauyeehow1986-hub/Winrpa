// CardioSys — Flutter build of the synthetic cardiology-information-system test target.
//
// Same workflow, data, event log and PDF as the other builds (see ../../DESIGN.md), drawn by
// Flutter into one FLUTTERVIEW child window. There are no other windows: sign-in, splash and
// the main screen share it (the runner retitles it), and every warning is a showDialog drawn
// into the canvas. Save As is the Windows shell dialog, opened by the C++ runner over the
// "cardiosys/native" method channel (windows/runner/flutter_window.cpp), so the app needs no
// package from pub.dev. Switches:
//   --no-ids   no Semantics(identifier:) anywhere and no tooltips on the icon-only toolbar
//              buttons, so Home has no name at all and must be found by place.
// Events go to %TEMP%\cardiosys\flutter-events.jsonl. All data is synthetic; this is a test
// target, not medical software.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const em = '—';
const titleSignIn = 'CardioSys $em Sign in';
const titleLoading = 'CardioSys $em Loading';
const titleMain = 'CardioSys $em Flutter';
const native = MethodChannel('cardiosys/native');

class Opt {
  static double chaos = 0.2;
  static int seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
  static bool fast = false;
  static bool ids = true;
  static String data = '';
  static Random rng = Random();
}

void parseArgs(List<String> a) {
  for (var i = 0; i < a.length; i++) {
    final nxt = i + 1 < a.length ? a[i + 1] : null;
    switch (a[i]) {
      case '--chaos':
        if (nxt != null) { Opt.chaos = double.tryParse(nxt) ?? Opt.chaos; i++; }
      case '--seed':
        if (nxt != null) { Opt.seed = int.tryParse(nxt) ?? Opt.seed; i++; }
      case '--data':
        if (nxt != null) { Opt.data = nxt; i++; }
      case '--fast':
        Opt.fast = true;
      case '--no-ids':
        Opt.ids = false;
    }
  }
  Opt.chaos = Opt.chaos.clamp(0.0, 1.0);
  Opt.rng = Random(Opt.seed);
  if (Opt.data.isEmpty) Opt.data = findData();
}

// The exe sits deep in build\windows\x64\runner\Release: walk up to stress\data.
String findData() {
  var d = File(Platform.resolvedExecutable).parent;
  for (var k = 0; k < 10; k++) {
    final f = File('${d.path}${Platform.pathSeparator}data${Platform.pathSeparator}procedures.csv');
    if (f.existsSync()) return f.path;
    if (d.parent.path == d.path) break;
    d = d.parent;
  }
  return '';
}

String two(int n) => n.toString().padLeft(2, '0');

void logEvent(String ev, [Map<String, Object?> kv = const {}]) {
  try {
    final t = DateTime.now().toUtc();
    final ts = '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}Z';
    final rec = <String, String>{'ts': ts, 'app': 'flutter', 'event': ev};
    kv.forEach((k, v) => rec[k] = '$v');
    final dir = Directory('${Platform.environment['TEMP'] ?? '.'}\\cardiosys');
    dir.createSync(recursive: true);
    File('${dir.path}\\flutter-events.jsonl')
        .writeAsStringSync('${jsonEncode(rec)}\n', mode: FileMode.append, flush: true);
  } catch (_) {
    // best-effort
  }
}

int delayMs(int lo, int hi) => Opt.fast ? 50 : lo + Opt.rng.nextInt(hi - lo);
bool sessionWarningDue() => Opt.chaos > 0 && Opt.rng.nextDouble() < Opt.chaos;

class Store {
  static List<Map<String, String>> procs = [];

  static bool load(String path) {
    final f = File(path);
    if (path.isEmpty || !f.existsSync()) return false;
    final lines = f.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2) return false;
    final head = lines.first.split(',');
    procs = [
      for (final f in lines.skip(1).map((l) => l.split(',')))
        {for (var i = 0; i < head.length; i++) head[i]: i < f.length ? f[i] : ''}
    ];
    return procs.isNotEmpty;
  }

  static Map<String, String>? find(String q) {
    final k = q.trim().toUpperCase();
    for (final r in procs) {
      if (r['proc_no']!.toUpperCase() == k) return r;
    }
    return null;
  }
}

List<String> reportLines(Map<String, String> r) => [
      'CardioSys - Cardiac Catheterisation Report',
      'SYNTHETIC TEST DATA - NOT A REAL PATIENT',
      '',
      'Procedure no: ${r['proc_no']}',
      'Patient: ${r['patient_name']}   MRN: ${r['mrn']}   DOB: ${r['dob']}   Sex: ${r['sex']}',
      'Procedure: ${r['procedure']}   Date: ${r['proc_date']}',
      'Cardiologist: ${r['cardiologist']}',
      '',
      'LVEF: ${r['lvef']}%   Aortic pressure: ${r['ao_pressure']} mmHg',
      'LVEDP: ${r['lv_edp']} mmHg   Cardiac output: ${r['cardiac_output']} L/min',
      'Medications: ${(r['medications'] ?? '').replaceAll(';', ', ')}',
      '',
      r['signed'] == 'Y' ? 'Report status: signed' : 'Report status: DRAFT (unsigned)',
    ];

// A one-page PDF written by hand, as the Win32 and Python builds do.
Uint8List makePdf(Map<String, String> r) {
  String esc(String s) {
    final b = StringBuffer();
    for (final c in s.runes) {
      if (c < 32 || c > 126) {
        b.write('?');
      } else if (c == 0x28 || c == 0x29 || c == 0x5C) {
        b.write('\\${String.fromCharCode(c)}');
      } else {
        b.writeCharCode(c);
      }
    }
    return b.toString();
  }

  final content = 'BT /F1 11 Tf 50 790 Td 16 TL\n${reportLines(r).map((l) => '(${esc(l)}) Tj T*\n').join()}ET\n';
  final objs = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length ${content.length} >>\nstream\n${content}endstream',
  ];
  final pdf = StringBuffer('%PDF-1.4\n');
  final offs = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offs.add(pdf.length);
    pdf.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final xref = pdf.length;
  pdf.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offs) {
    pdf.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(ascii.encode(pdf.toString()));
}

int writePdf(Map<String, String> r, String path) {
  final data = makePdf(r);
  final tmp = File('$path.part');
  tmp.writeAsBytesSync(data, flush: true);
  tmp.renameSync(path);
  logEvent('saved', {'proc_no': r['proc_no'], 'path': path, 'bytes': data.length});
  return data.length;
}

// Semantics(identifier:) on a leaf control, merged into the control's own node, unless --no-ids.
Widget ided(String id, Widget child) =>
    Opt.ids ? MergeSemantics(child: Semantics(identifier: id, child: child)) : child;

void main(List<String> args) {
  parseArgs(args);
  logEvent('start', {
    'seed': Opt.seed,
    'chaos': Opt.chaos.toStringAsFixed(3),
    'build': Opt.ids ? 'flutter' : 'flutter-noids',
    'pid': pid,
  });
  final ok = Store.load(Opt.data);
  runApp(CardioApp(dataOk: ok));
}

class CardioApp extends StatelessWidget {
  const CardioApp({super.key, required this.dataOk});
  final bool dataOk;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'CardioSys',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF483D8B), useMaterial3: true),
        home: dataOk
            ? const Shell()
            : const Scaffold(body: Center(child: Text('Could not load the procedure list (data/procedures.csv).'))),
      );
}

enum Phase { login, splash, main }

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with TickerProviderStateMixin {
  static const tabNames = ['Summary', 'Procedure', 'Haemodynamics', 'Medications', 'Reports'];
  static const meds = 3, reports = 4;

  Phase phase = Phase.login;
  final user = TextEditingController();
  final pw = TextEditingController();
  final pwFocus = FocusNode();
  double splash = 0;

  // main screen
  bool onRecord = false;
  final procBox = TextEditingController();
  final procFocus = FocusNode();
  bool searching = false;
  Map<String, String>? found;
  bool selected = false;
  Map<String, String>? current;
  late final TabController tabs = TabController(length: tabNames.length, vsync: this);
  int shownTab = 0;
  int prevTab = 0;
  String status = 'Ready. Enter a procedure number.';
  int modal = 0; // dialogs and Save As open

  void setTitle(String t) => native.invokeMethod('setTitle', t);
  void setStatus(String s) => setState(() => status = s);

  Future<String> ask(String text, List<String> buttons) async {
    logEvent('dialog', {'text': text, 'kind': 'flutter'});
    modal++;
    final answer = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('CardioSys'),
            content: ided('modalText', Text(text)),
            actions: [
              for (final b in buttons)
                ided('${b.toLowerCase()}Button',
                    TextButton(onPressed: () => Navigator.of(ctx).pop(b), child: Text(b))),
            ],
          ),
        ) ??
        'Cancel';
    modal--;
    logEvent('dialog_answer', {'text': text, 'answer': answer});
    return answer;
  }

  Future<void> maybeSessionWarning() async {
    if (sessionWarningDue()) await ask('Session will expire in 5 minutes.', ['OK']);
  }

  // ---- sign-in and splash ----------------------------------------------------------------

  Future<void> tryLogin() async {
    final u = user.text.trim();
    if (u == 'cardio1' && pw.text == 'Test-1234') {
      // synthetic test account
      logEvent('login_ok', {'user': u});
      setState(() => phase = Phase.splash);
      setTitle(titleLoading);
      final total = Opt.fast ? 300 : 2000 + Opt.rng.nextInt(4000);
      final sw = Stopwatch()..start();
      Timer.periodic(const Duration(milliseconds: 50), (t) {
        setState(() => splash = min(1.0, sw.elapsedMilliseconds / total));
        if (sw.elapsedMilliseconds >= total) {
          t.cancel();
          setState(() => phase = Phase.main);
          setTitle(titleMain);
          WidgetsBinding.instance.addPostFrameCallback((_) => procFocus.requestFocus());
        }
      });
    } else {
      logEvent('login_fail', {'user': u});
      await ask('Wrong user ID or password.', ['OK']);
      pw.clear();
      pwFocus.requestFocus();
    }
  }

  Widget buildLogin() => Center(
        child: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('CardioSys', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const Text('Cardiology Information System (synthetic test build)', style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 20),
              // Labels beside the fields, not InputDecoration.labelText: the edits get no name.
              const Text('User ID'),
              ided('userEdit', TextField(controller: user, autofocus: true)),
              const SizedBox(height: 12),
              const Text('Password'),
              ided('passwordEdit',
                  TextField(controller: pw, focusNode: pwFocus, obscureText: true, onSubmitted: (_) => tryLogin())),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: ided('loginButton', FilledButton(onPressed: tryLogin, child: const Text('Log in'))),
              ),
            ],
          ),
        ),
      );

  Widget buildSplash() => Center(
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(border: Border.all(color: Colors.blueGrey, width: 2)),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('CardioSys', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
            const Text('Loading worklists and reference data...'),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: splash),
          ]),
        ),
      );

  // ---- search and open -------------------------------------------------------------------

  void startSearch() {
    final q = procBox.text.trim();
    if (q.isEmpty || searching) return;
    logEvent('search', {'proc_no': q});
    setState(() {
      searching = true;
      found = null;
      selected = false;
      status = 'Searching...';
    });
    Timer(Duration(milliseconds: delayMs(300, 1200)), () => finishSearch(q));
  }

  Future<void> finishSearch(String q) async {
    setState(() => searching = false);
    final r = Store.find(q);
    if (r == null) {
      setStatus('No match.');
      await ask('No procedure found for $q.', ['OK']);
      procFocus.requestFocus();
      return;
    }
    setState(() {
      found = r;
      status = '1 procedure found. Select it, then Open.';
    });
  }

  void openRecord() {
    final r = found;
    if (!selected || r == null) return;
    logEvent('open', {'proc_no': r['proc_no']});
    setState(() {
      current = r;
      onRecord = true;
      tabs.index = 0;
      shownTab = prevTab = 0;
      status = 'Record open: ${r['proc_no']}';
    });
  }

  Widget buildHome() {
    final r = found;
    DataCell cell(String? v) => DataCell(Text(v ?? ''));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Procedure search', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const Text('Find a catheterisation procedure by its number, e.g. CP-2026-0001.', style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 12),
        Row(children: [
          const Text('Procedure no.'),
          const SizedBox(width: 12),
          SizedBox(
            width: 200,
            child: ided('procEdit', TextField(
                controller: procBox, focusNode: procFocus, autofocus: true, onSubmitted: (_) => startSearch())),
          ),
          const SizedBox(width: 12),
          ided('searchButton', FilledButton.tonal(onPressed: searching ? null : startSearch, child: const Text('Search'))),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          height: 300,
          child: SingleChildScrollView(
            child: DataTable(
              showCheckboxColumn: false,
              columns: const [
                DataColumn(label: Text('Procedure no.')),
                DataColumn(label: Text('MRN')),
                DataColumn(label: Text('Patient')),
                DataColumn(label: Text('Procedure')),
                DataColumn(label: Text('Date')),
                DataColumn(label: Text('Cardiologist')),
              ],
              rows: [
                if (r != null)
                  DataRow(
                    selected: selected,
                    onSelectChanged: (v) => setState(() => selected = v ?? false),
                    cells: [
                      for (final k in ['proc_no', 'mrn', 'patient_name', 'procedure', 'proc_date', 'cardiologist']) cell(r[k])
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        ided('openButton', OutlinedButton(onPressed: selected && r != null ? openRecord : null, child: const Text('Open'))),
      ]),
    );
  }

  // ---- record tabs -----------------------------------------------------------------------

  void onTabTap(int t) {
    if (t == shownTab || current == null) return;
    final frm = prevTab;
    final mf = current!['missing_field'] ?? '';
    // TabBar has already moved; put it back until the change is allowed.
    tabs.index = frm;
    if (t == reports && frm == meds && mf.isNotEmpty) {
      () async {
        if (await ask('Record not filled: $mf is missing. Continue anyway?', ['Yes', 'No']) == 'Yes' && current != null) {
          await enterTab(t);
        }
      }();
      return;
    }
    enterTab(t);
  }

  Future<void> enterTab(int t) async {
    tabs.index = t;
    await maybeSessionWarning();
    if (current == null) return;
    prevTab = t;
    logEvent('tab', {'proc_no': current!['proc_no'], 'tab': tabNames[t]});
    setState(() => shownTab = t);
  }

  Widget line(String k, String? v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 230, child: Text(k, style: const TextStyle(color: Colors.black54))),
          Text((v ?? '').isEmpty ? '—' : v!),
        ]),
      );

  Widget tabContent() {
    final r = current!;
    final mf = r['missing_field'] ?? '';
    switch (shownTab) {
      case 0:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          line('Patient', r['patient_name']), line('MRN', r['mrn']), line('Date of birth', r['dob']), line('Sex', r['sex']),
          line('Report', r['signed'] == 'Y' ? 'Signed' : 'Unsigned draft'),
        ]);
      case 1:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          line('Procedure', r['procedure']), line('Date', r['proc_date']), line('Cardiologist', r['cardiologist']),
          line('Access site', mf == 'Access site' ? '' : 'Right radial'),
        ]);
      case 2:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          line('LVEF (%)', r['lvef']), line('Aortic pressure (mmHg)', r['ao_pressure']), line('LVEDP (mmHg)', r['lv_edp']),
          line('Cardiac output (L/min)', r['cardiac_output']),
          line('Fluoroscopy time', mf == 'Fluoroscopy time' ? '' : '8.4 min'),
          line('Contrast volume', mf == 'Contrast volume' ? '' : '120 mL'),
          const SizedBox(height: 12),
          // Drawn with CustomPaint and nothing else: no semantics node, pixels only.
          CustomPaint(size: const Size(640, 120), painter: EcgPainter(r['proc_no'].hashCode)),
        ]);
      case 3:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final m in (r['medications'] ?? '').split(';')) line('Medication', m.trim()),
        ]);
      default:
        final docs = [
          '${r['proc_no']}_cath_report.pdf  (${r['signed'] == 'Y' ? 'signed' : 'draft'})',
          'Consent form (scanned)',
          'Discharge letter (pending)',
        ];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Documents', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          SizedBox(
            width: 520,
            height: 150,
            child: ListView(children: [
              for (var i = 0; i < docs.length; i++) ListTile(dense: true, selected: i == 0, title: Text(docs[i]), onTap: () {}),
            ]),
          ),
          const Text('Use Actions › Export PDF... to save the catheterisation report.', style: TextStyle(color: Colors.grey)),
        ]);
    }
  }

  Widget buildRecord() {
    final r = current!;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ided('recordHeader', Text(
            '${r['patient_name']}   MRN ${r['mrn']}   DOB ${r['dob']}   ${r['sex']}   •   ${r['proc_no']}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
        const SizedBox(height: 8),
        TabBar(
          controller: tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          onTap: onTabTap,
          tabs: [for (final t in tabNames) Tab(text: t)],
        ),
        const SizedBox(height: 12),
        Expanded(child: SingleChildScrollView(child: tabContent())),
      ]),
    );
  }

  // ---- export, home ----------------------------------------------------------------------

  Future<void> tryExport() async {
    final r = current;
    if (r == null || !onRecord || shownTab != reports) {
      setStatus("Open a record's Reports tab to export.");
      return;
    }
    if (r['signed'] != 'Y' && await ask('Unsigned report. Export a draft copy?', ['Yes', 'No']) != 'Yes') return;
    await maybeSessionWarning();
    final docs = '${Platform.environment['USERPROFILE'] ?? ''}\\Documents';
    modal++;
    String? path;
    try {
      path = await native.invokeMethod<String>('saveAs', {'name': '${r['proc_no']}_cath_report.pdf', 'dir': docs});
    } finally {
      modal--;
    }
    if (path == null || path.isEmpty) {
      logEvent('save_cancel', {'proc_no': r['proc_no']});
      return;
    }
    try {
      writePdf(r, path);
      setStatus('Saved $path');
    } on FileSystemException {
      await ask('Could not write $path.', ['OK']);
    }
  }

  void homeClick() {
    if (current == null || modal > 0) return;
    logEvent('home');
    setState(() {
      current = found = null;
      selected = false;
      onRecord = false;
      procBox.clear();
      status = 'Ready. Enter a procedure number.';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => procFocus.requestFocus());
  }

  Widget buildMain() {
    Widget menu(String label, List<PopupMenuEntry<String>> items, void Function(String) pick, String id) => ided(
        id,
        PopupMenuButton<String>(
          tooltip: '',
          onSelected: pick,
          itemBuilder: (_) => items,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Text(label)),
        ));
    // Icon-only toolbar buttons. With --no-ids they have no tooltip, so no name.
    Widget tool(IconData icon, String tip, VoidCallback? onPressed, String id) =>
        ided(id, IconButton(icon: Icon(icon, size: 20), tooltip: Opt.ids ? tip : null, onPressed: onPressed));
    return Column(children: [
      Container(
        color: const Color(0xFFF3F1FA),
        child: Row(children: [
          menu('File', const [PopupMenuItem(value: 'exit', child: Text('Exit'))], (_) => exit(0), 'fileMenu'),
          menu('Actions', const [
            PopupMenuItem(enabled: false, child: Text('Print...')),
            PopupMenuItem(value: 'export', child: Text('Export PDF...')),
            PopupMenuDivider(),
            PopupMenuItem(enabled: false, child: Text('Sign report')),
          ], (_) => tryExport(), 'actionsMenu'),
        ]),
      ),
      Row(children: [
        tool(Icons.home_outlined, 'Home', homeClick, 'homeButton'),
        tool(Icons.refresh, 'Refresh', null, 'refreshButton'),
        const SizedBox(height: 24, child: VerticalDivider()),
        tool(Icons.print_outlined, 'Print', null, 'printButton'),
      ]),
      const Divider(height: 1),
      Expanded(child: onRecord && current != null ? buildRecord() : buildHome()),
      Container(
        width: double.infinity,
        color: const Color(0xFFEDEDED),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: ided('statusLabel', Text(status)),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: switch (phase) { Phase.login => buildLogin(), Phase.splash => buildSplash(), Phase.main => buildMain() },
      );
}

// A synthetic lead II trace on ECG paper, from a seed: P wave, QRS, T wave per beat.
class EcgPainter extends CustomPainter {
  EcgPainter(this.seed);
  final int seed;

  @override
  void paint(Canvas c, Size s) {
    final minor = Paint()..color = const Color(0xFFF6D5D2);
    final major = Paint()..color = const Color(0xFFE8A39C);
    for (var x = 0.0; x <= s.width; x += 8) {
      c.drawLine(Offset(x, 0), Offset(x, s.height), (x / 8) % 5 == 0 ? major : minor);
    }
    for (var y = 0.0; y <= s.height; y += 8) {
      c.drawLine(Offset(0, y), Offset(s.width, y), (y / 8) % 5 == 0 ? major : minor);
    }
    final pen = Paint()
      ..color = const Color(0xFF202020)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final base = s.height * 0.62;
    final beat = 90.0 + (seed.abs() % 30);
    double v(double ph) {
      double g(double mu, double sd, double a) => a * exp(-pow(ph - mu, 2) / (2 * sd * sd));
      return g(0.18, 0.025, 7) + g(0.30, 0.008, -6) + g(0.33, 0.010, 46) + g(0.36, 0.009, -12) + g(0.58, 0.05, 12);
    }

    final p = Path()..moveTo(0, base - v(0));
    for (var x = 1.0; x <= s.width; x++) {
      p.lineTo(x, base - v((x % beat) / beat));
    }
    c.drawPath(p, pen);
  }

  @override
  bool shouldRepaint(EcgPainter old) => old.seed != seed;
}
