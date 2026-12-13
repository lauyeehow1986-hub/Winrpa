// CardioSys — Java Swing build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the other builds (see ../DESIGN.md), written the way a
// typical Swing line-of-business app is. What it gives winrpa that the other builds don't:
//   - Swing draws every control itself inside one SunAwtFrame. Without the Java Access Bridge
//     (off by default), UI Automation sees each top-level window as one opaque pane: no edits,
//     no buttons, no table, no tabs.
//   - Message boxes are JOptionPanes and Save As is a JFileChooser: Java-drawn dialogs in their
//     own SunAwtDialog windows, with no shell dialog anywhere.
//   - With the Access Bridge on (jabswitch -enable), the same controls are reachable through
//     JAB, not UIA.
//   - Home is an icon-only toolbar button; its icon is written to swing/home_icon.png as an
//     image template (only icon pixels, so it matches on any background).
//   - The worklist is a JTable of --rows rows (default 2000); search selects and scrolls to the row.
//
// Build: build.cmd (JDK 25 javac + jar, then jpackage --type app-image)
// Run:   CardioSysSwing.exe [--chaos 0.2] [--seed N] [--fast] [--rows 2000] [--no-jab] [--data path]
// Log:   %TEMP%\cardiosys\swing-events.jsonl
// All data is synthetic. This is a test target, not medical software.

import java.awt.*;
import java.awt.event.*;
import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.List;
import javax.imageio.ImageIO;
import javax.swing.*;
import javax.swing.table.DefaultTableModel;

public class CardioSysSwing {
    static final String KIND = "swing";
    static final String TITLE = "CardioSys — Swing";
    static final String SIGN_IN = "CardioSys — Sign in";
    static final String CAPTION = "CardioSys";
    static final String[] TAB_NAMES = {"Summary", "Procedure", "Haemodynamics", "Medications", "Reports"};
    static final int MEDS_TAB = 3, REPORTS_TAB = 4;

    // ---- options ---------------------------------------------------------------------------
    static double chaos = 0.2;
    static long seed = System.currentTimeMillis() & 0x7FFFFFFF;
    static boolean fast = false;
    static boolean noJab = false;
    static int rows = 2000;
    static String dataPath = null;
    static Random rng;

    static Path findRoot() {
        try {
            Path dir = Paths.get(CardioSysSwing.class.getProtectionDomain().getCodeSource().getLocation().toURI());
            for (int i = 0; i < 8 && dir != null; i++) {
                if (Files.exists(dir.resolve("data/procedures.csv"))) return dir;
                if (Files.exists(dir.resolve("stress/data/procedures.csv"))) return dir.resolve("stress");
                dir = dir.getParent();
            }
        } catch (Exception ignored) { }
        return null;
    }

    static void parseArgs(String[] a) {
        for (int i = 0; i < a.length; i++) {
            String n = i + 1 < a.length ? a[i + 1] : null;
            switch (a[i]) {
                case "--chaos" -> { if (n != null) { chaos = Double.parseDouble(n); i++; } }
                case "--seed" -> { if (n != null) { seed = Long.parseLong(n); i++; } }
                case "--rows" -> { if (n != null) { rows = Integer.parseInt(n); i++; } }
                case "--data" -> { if (n != null) { dataPath = n; i++; } }
                case "--fast" -> fast = true;
                case "--no-jab" -> noJab = true;
                default -> { }
            }
        }
        chaos = Math.max(0, Math.min(1, chaos));
        rng = new Random(seed);
    }

    // ---- event log: one JSON object per line in %TEMP%\cardiosys\swing-events.jsonl -----------
    static String esc(String s) {
        StringBuilder b = new StringBuilder();
        for (char c : s.toCharArray()) {
            if (c == '"' || c == '\\') b.append('\\').append(c);
            else if (c < 32) b.append(String.format("\\u%04x", (int) c));
            else b.append(c);
        }
        return b.toString();
    }

    static synchronized void logEvent(String ev, String... kv) {
        try {
            Path dir = Paths.get(System.getenv().getOrDefault("TEMP", "."), "cardiosys");
            Files.createDirectories(dir);
            String ts = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC).format(Instant.now());
            StringBuilder line = new StringBuilder("{\"ts\":\"" + ts + "\",\"app\":\"" + KIND + "\",\"event\":\"" + esc(ev) + "\"");
            for (int i = 0; i + 1 < kv.length; i += 2) line.append(",\"").append(esc(kv[i])).append("\":\"").append(esc(kv[i + 1])).append('"');
            line.append("}\n");
            Files.writeString(dir.resolve(KIND + "-events.jsonl"), line, StandardCharsets.UTF_8,
                StandardOpenOption.CREATE, StandardOpenOption.APPEND);
        } catch (IOException ignored) { } // best-effort
    }

    // ---- data ------------------------------------------------------------------------------
    static final class Row {
        String procNo, mrn, patientName, dob, sex, procedure, procDate, cardiologist,
            lvef, aoPressure, lvEdp, cardiacOutput, medications, missingField, signedFlag;
        boolean filler;
    }

    static final List<Row> procs = new ArrayList<>();
    static final List<Row> worklist = new ArrayList<>();

    static boolean load(String file) {
        try {
            List<String> lines = Files.readAllLines(Paths.get(file), StandardCharsets.UTF_8);
            List<String> head = Arrays.asList(lines.get(0).trim().split(","));
            for (String line : lines.subList(1, lines.size())) {
                if (line.isBlank()) continue;
                String[] f = line.trim().split(",", -1);
                java.util.function.Function<String, String> g = k -> {
                    int i = head.indexOf(k);
                    return i >= 0 && i < f.length ? f[i] : "";
                };
                Row r = new Row();
                r.procNo = g.apply("proc_no"); r.mrn = g.apply("mrn"); r.patientName = g.apply("patient_name");
                r.dob = g.apply("dob"); r.sex = g.apply("sex"); r.procedure = g.apply("procedure");
                r.procDate = g.apply("proc_date"); r.cardiologist = g.apply("cardiologist");
                r.lvef = g.apply("lvef"); r.aoPressure = g.apply("ao_pressure"); r.lvEdp = g.apply("lv_edp");
                r.cardiacOutput = g.apply("cardiac_output"); r.medications = g.apply("medications");
                r.missingField = g.apply("missing_field"); r.signedFlag = g.apply("signed");
                procs.add(r);
            }
        } catch (Exception e) {
            return false;
        }
        Random fr = new Random(7);
        String[] names = {"Tan", "Lim", "Ng", "Lee", "Wong", "Chua", "Goh", "Ong", "Koh", "Teo"};
        String[] given = {"Wei", "Mei", "Hui", "Jun", "Ling", "Kai", "Yan", "Hao", "Xin", "Min"};
        String[] kinds = {"Coronary angiogram", "PCI with stent (LAD)", "Right heart cath", "Pacemaker check"};
        String[] docs = {"Dr P. Nair", "Dr A. Seow", "Dr L. Chen", "Dr R. Iyer"};
        for (int i = 0; i < Math.max(0, rows - procs.size()); i++) {
            Row r = new Row();
            r.filler = true;
            r.procNo = String.format("CP-2025-%05d", i + 1);
            r.mrn = String.format("M%07d", 1000000 + fr.nextInt(9000000));
            r.patientName = given[fr.nextInt(given.length)] + " " + names[fr.nextInt(names.length)];
            r.procedure = kinds[fr.nextInt(kinds.length)];
            r.procDate = String.format("2025-%02d-%02d", 1 + fr.nextInt(12), 1 + fr.nextInt(28));
            r.cardiologist = docs[fr.nextInt(docs.length)];
            worklist.add(r);
        }
        worklist.addAll(procs);
        return !procs.isEmpty();
    }

    // One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
    static byte[] makePdf(Row r) {
        java.util.function.Function<String, String> pesc = s -> {
            StringBuilder b = new StringBuilder();
            for (char c : s.toCharArray()) {
                if (c < 32 || c > 126) b.append('?');
                else if (c == '(' || c == ')' || c == '\\') b.append('\\').append(c);
                else b.append(c);
            }
            return b.toString();
        };
        String[] lines = {
            "CardioSys - Cardiac Catheterisation Report",
            "SYNTHETIC TEST DATA - NOT A REAL PATIENT",
            "",
            "Procedure no: " + r.procNo,
            "Patient: " + r.patientName + "   MRN: " + r.mrn + "   DOB: " + r.dob + "   Sex: " + r.sex,
            "Procedure: " + r.procedure + "   Date: " + r.procDate,
            "Cardiologist: " + r.cardiologist,
            "",
            "LVEF: " + r.lvef + "%   Aortic pressure: " + r.aoPressure + " mmHg",
            "LVEDP: " + r.lvEdp + " mmHg   Cardiac output: " + r.cardiacOutput + " L/min",
            "Medications: " + r.medications.replace(";", ", "),
            "",
            "Y".equals(r.signedFlag) ? "Report status: signed" : "Report status: DRAFT (unsigned)"};
        StringBuilder content = new StringBuilder("BT /F1 11 Tf 50 790 Td 16 TL\n");
        for (String l : lines) content.append('(').append(pesc.apply(l)).append(") Tj T*\n");
        content.append("ET\n");
        String[] objs = {
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length " + content.length() + " >>\nstream\n" + content + "endstream"};
        StringBuilder pdf = new StringBuilder("%PDF-1.4\n");
        List<Integer> offs = new ArrayList<>();
        for (int i = 0; i < objs.length; i++) {
            offs.add(pdf.length());
            pdf.append(i + 1).append(" 0 obj\n").append(objs[i]).append("\nendobj\n");
        }
        int xref = pdf.length();
        pdf.append("xref\n0 ").append(objs.length + 1).append("\n0000000000 65535 f \n");
        for (int o : offs) pdf.append(String.format("%010d 00000 n \n", o));
        pdf.append("trailer\n<< /Size ").append(objs.length + 1).append(" /Root 1 0 R >>\nstartxref\n")
           .append(xref).append("\n%%EOF\n");
        return pdf.toString().getBytes(StandardCharsets.US_ASCII);
    }

    // ---- dialogs ---------------------------------------------------------------------------
    // JOptionPane, logged like the other builds' message boxes. Returns the button text.
    static String ask(Component parent, String text, String... buttons) {
        logEvent("dialog", "text", text, "kind", "joptionpane");
        int type = buttons.length > 1 ? JOptionPane.QUESTION_MESSAGE
                 : text.startsWith("Session") ? JOptionPane.INFORMATION_MESSAGE : JOptionPane.WARNING_MESSAGE;
        int r = JOptionPane.showOptionDialog(parent, text, CAPTION, JOptionPane.DEFAULT_OPTION, type, null,
            buttons, buttons[0]);
        String answer = r >= 0 ? buttons[r] : (buttons.length > 1 ? "No" : "OK");
        logEvent("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    static void maybeSessionWarning(Component parent) {
        if (chaos > 0 && rng.nextDouble() < chaos) ask(parent, "Session will expire in 5 minutes.", "OK");
    }

    // ---- the Home icon: a 24x24 gold house with a brown door --------------------------------
    static final Color GOLD = new Color(242, 191, 51), DOOR = new Color(89, 51, 26);

    static Color iconPixel(int x, int y) {
        boolean roof = y < 11 && Math.abs(x - 11.5) <= y + 0.5;
        boolean body = y >= 11 && y <= 21 && x >= 5 && x <= 18;
        boolean door = y >= 15 && y <= 21 && x >= 10 && x <= 13;
        if (door) return DOOR;
        if (roof || body) return GOLD;
        return null;
    }

    static ImageIcon homeIcon(Path root) {
        BufferedImage img = new BufferedImage(24, 24, BufferedImage.TYPE_INT_ARGB);
        for (int y = 0; y < 24; y++) for (int x = 0; x < 24; x++) {
            Color c = iconPixel(x, y);
            if (c != null) img.setRGB(x, y, c.getRGB());
        }
        // Template for image search: rows 5-21, columns 7-16, where no background shows through.
        if (root != null) {
            File tpl = root.resolve("swing/home_icon.png").toFile();
            if (!tpl.exists()) {
                BufferedImage t = new BufferedImage(10, 17, BufferedImage.TYPE_INT_RGB);
                for (int y = 0; y < 17; y++) for (int x = 0; x < 10; x++) t.setRGB(x, y, iconPixel(x + 7, y + 5).getRGB());
                try { ImageIO.write(t, "png", tpl); } catch (IOException ignored) { }
            }
        }
        return new ImageIcon(img);
    }

    // ---- login and splash ------------------------------------------------------------------
    static void showLogin(Runnable onOk) {
        JFrame f = new JFrame(SIGN_IN);
        f.setDefaultCloseOperation(WindowConstants.EXIT_ON_CLOSE);
        JTextField user = new JTextField(18);
        JPasswordField pass = new JPasswordField(18);
        JButton login = new JButton("Log in");
        JPanel p = new JPanel(new GridBagLayout());
        p.setBorder(BorderFactory.createEmptyBorder(24, 24, 24, 24));
        GridBagConstraints c = new GridBagConstraints();
        c.insets = new Insets(4, 4, 4, 4);
        c.anchor = GridBagConstraints.WEST;
        JLabel title = new JLabel("CardioSys");
        title.setFont(title.getFont().deriveFont(Font.BOLD, 20f));
        c.gridx = 0; c.gridy = 0; c.gridwidth = 2; p.add(title, c);
        c.gridy = 1; p.add(new JLabel("Cardiology information system (synthetic test data)"), c);
        c.gridwidth = 1;
        c.gridy = 2; c.gridx = 0; p.add(new JLabel("User name"), c);
        c.gridx = 1; p.add(user, c);
        c.gridy = 3; c.gridx = 0; p.add(new JLabel("Password"), c);
        c.gridx = 1; p.add(pass, c);
        c.gridy = 4; c.gridx = 1; c.anchor = GridBagConstraints.EAST; p.add(login, c);
        ActionListener go = e -> {
            String u = user.getText().trim();
            if (u.equals("cardio1") && new String(pass.getPassword()).equals("Test-1234")) { // synthetic test account
                logEvent("login_ok", "user", u);
                f.dispose();
                onOk.run();
            } else {
                logEvent("login_fail", "user", u);
                pass.setText("");
                ask(f, "Invalid user name or password.", "OK");
                pass.requestFocusInWindow();
            }
        };
        login.addActionListener(go);
        pass.addActionListener(go);
        f.getRootPane().setDefaultButton(login);
        f.setContentPane(p);
        f.pack();
        f.setLocationRelativeTo(null);
        f.setVisible(true);
        user.requestFocusInWindow();
    }

    static void showSplash(Runnable then) {
        JWindow w = new JWindow();
        JPanel p = new JPanel(new BorderLayout(8, 8));
        p.setBorder(BorderFactory.createCompoundBorder(BorderFactory.createLineBorder(new Color(70, 130, 180), 2),
            BorderFactory.createEmptyBorder(24, 24, 24, 24)));
        JLabel t = new JLabel("CardioSys");
        t.setFont(t.getFont().deriveFont(Font.BOLD, 20f));
        p.add(t, BorderLayout.NORTH);
        p.add(new JLabel("Loading worklist ..."), BorderLayout.CENTER);
        JProgressBar bar = new JProgressBar();
        bar.setIndeterminate(true);
        p.add(bar, BorderLayout.SOUTH);
        w.setContentPane(p);
        w.setSize(420, 150);
        w.setLocationRelativeTo(null);
        w.setVisible(true);
        javax.swing.Timer tm = new javax.swing.Timer(fast ? 200 : 1500 + rng.nextInt(2500), e -> { w.dispose(); then.run(); });
        tm.setRepeats(false);
        tm.start();
    }

    // ---- main window -----------------------------------------------------------------------
    static final class Main extends JFrame {
        final CardLayout cards = new CardLayout();
        final JPanel center = new JPanel(cards);
        final JTextField procBox = new JTextField(14);
        final JButton searchBtn = new JButton("Search");
        final JButton openBtn = new JButton("Open");
        final DefaultTableModel model = new DefaultTableModel(
            new String[] {"Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"}, 0) {
            @Override public boolean isCellEditable(int r, int c) { return false; }
        };
        final JTable grid = new JTable(model);
        final JLabel status = new JLabel(" ");
        final JLabel header = new JLabel(" ");
        final JTabbedPane tabs = new JTabbedPane();
        final JPanel[] tabBodies = new JPanel[TAB_NAMES.length];
        Row current = null;
        int foundIndex = -1;
        int prevTab = 0;
        boolean reverting = false;
        String pendingQuery = null;

        Main(Path root) {
            super(TITLE);
            setDefaultCloseOperation(WindowConstants.EXIT_ON_CLOSE);
            setSize(1000, 680);
            setLocationRelativeTo(null);

            JMenuBar mb = new JMenuBar();
            JMenu file = new JMenu("File");
            file.setMnemonic('F');
            JMenuItem exit = new JMenuItem("Exit");
            exit.addActionListener(e -> dispose());
            file.add(exit);
            JMenu actions = new JMenu("Actions");
            actions.setMnemonic('A');
            JMenuItem print = new JMenuItem("Print...");
            print.setEnabled(false);
            JMenuItem export = new JMenuItem("Export PDF...");
            export.addActionListener(e -> exportPdf());
            actions.add(print);
            actions.add(export);
            mb.add(file);
            mb.add(actions);
            setJMenuBar(mb);

            JToolBar bar = new JToolBar();
            bar.setFloatable(false);
            JButton home = new JButton(homeIcon(root));
            home.setToolTipText("Home");
            home.setFocusable(false);
            home.addActionListener(e -> goHome());
            bar.add(home);
            bar.addSeparator();
            JLabel brand = new JLabel("CardioSys");
            brand.setFont(brand.getFont().deriveFont(Font.BOLD));
            bar.add(brand);

            center.add(buildHome(), "home");
            center.add(buildRecord(), "record");
            status.setBorder(BorderFactory.createEmptyBorder(4, 8, 4, 8));

            JPanel content = new JPanel(new BorderLayout());
            content.add(bar, BorderLayout.NORTH);
            content.add(center, BorderLayout.CENTER);
            content.add(status, BorderLayout.SOUTH);
            setContentPane(content);
            setStatus("Ready.");
        }

        JPanel buildHome() {
            JPanel p = new JPanel(new BorderLayout(8, 8));
            p.setBorder(BorderFactory.createEmptyBorder(12, 16, 12, 16));
            JLabel h = new JLabel("Procedure search");
            h.setFont(h.getFont().deriveFont(Font.BOLD, 16f));
            JPanel row = new JPanel(new FlowLayout(FlowLayout.LEFT, 8, 4));
            JLabel lab = new JLabel("Procedure no.");
            lab.setLabelFor(procBox);
            row.add(lab);
            row.add(procBox);
            row.add(searchBtn);
            searchBtn.addActionListener(e -> doSearch());
            procBox.addActionListener(e -> doSearch());
            JPanel top = new JPanel(new BorderLayout());
            top.add(h, BorderLayout.NORTH);
            top.add(row, BorderLayout.CENTER);
            p.add(top, BorderLayout.NORTH);

            for (Row r : worklist) model.addRow(new Object[] {r.procNo, r.mrn, r.patientName, r.procedure, r.procDate, r.cardiologist});
            grid.setSelectionMode(ListSelectionModel.SINGLE_SELECTION);
            grid.setFillsViewportHeight(true);
            grid.getSelectionModel().addListSelectionListener(e -> {
                int i = grid.getSelectedRow();
                foundIndex = i;
                openBtn.setEnabled(i >= 0 && !worklist.get(i).filler);
            });
            grid.addMouseListener(new MouseAdapter() {
                @Override public void mouseClicked(MouseEvent e) { if (e.getClickCount() == 2) openFound(); }
            });
            p.add(new JScrollPane(grid), BorderLayout.CENTER);
            openBtn.setEnabled(false);
            openBtn.addActionListener(e -> openFound());
            JPanel south = new JPanel(new FlowLayout(FlowLayout.LEFT));
            south.add(openBtn);
            p.add(south, BorderLayout.SOUTH);
            return p;
        }

        JPanel buildRecord() {
            JPanel p = new JPanel(new BorderLayout(8, 8));
            p.setBorder(BorderFactory.createEmptyBorder(12, 16, 12, 16));
            header.setFont(header.getFont().deriveFont(Font.BOLD, 15f));
            p.add(header, BorderLayout.NORTH);
            for (int i = 0; i < TAB_NAMES.length; i++) {
                tabBodies[i] = new JPanel(new BorderLayout());
                tabs.addTab(TAB_NAMES[i], tabBodies[i]);
            }
            tabs.addChangeListener(e -> onTab(tabs.getSelectedIndex()));
            p.add(tabs, BorderLayout.CENTER);
            return p;
        }

        void setStatus(String s) { status.setText(s); }

        void doSearch() {
            String q = procBox.getText().trim().toUpperCase();
            if (q.isEmpty() || !searchBtn.isEnabled()) return;
            logEvent("search", "proc_no", q);
            setStatus("Searching ...");
            searchBtn.setEnabled(false);
            pendingQuery = q;
            javax.swing.Timer t = new javax.swing.Timer(fast ? 50 : 300 + rng.nextInt(900), e -> finishSearch());
            t.setRepeats(false);
            t.start();
        }

        void finishSearch() {
            searchBtn.setEnabled(true);
            int idx = -1;
            for (int i = 0; i < worklist.size(); i++) {
                Row r = worklist.get(i);
                if (!r.filler && r.procNo.equalsIgnoreCase(pendingQuery)) { idx = i; break; }
            }
            if (idx < 0) {
                setStatus("No match.");
                ask(this, "No procedure found for " + pendingQuery + ".", "OK");
                procBox.requestFocusInWindow();
                return;
            }
            grid.setRowSelectionInterval(idx, idx);
            grid.scrollRectToVisible(grid.getCellRect(Math.max(0, idx - 2), 0, true));
            grid.scrollRectToVisible(grid.getCellRect(idx, 0, true));
            setStatus("Found at row " + (idx + 1) + ". Open it.");
        }

        void openFound() {
            if (foundIndex < 0 || worklist.get(foundIndex).filler) return;
            current = worklist.get(foundIndex);
            logEvent("open", "proc_no", current.procNo);
            for (JPanel b : tabBodies) b.removeAll();
            header.setText(current.procNo + "  " + current.patientName + "  (" + current.mrn + ")");
            reverting = true;
            tabs.setSelectedIndex(0);
            reverting = false;
            prevTab = 0;
            showTab(0);
            cards.show(center, "record");
            setStatus("Record open: " + current.procNo);
        }

        void onTab(int t) {
            if (reverting || current == null || t == prevTab || t < 0) return;
            if (t == REPORTS_TAB && prevTab == MEDS_TAB && !current.missingField.isEmpty()) {
                // Hold the change: go back to Medications and ask.
                reverting = true;
                tabs.setSelectedIndex(MEDS_TAB);
                reverting = false;
                String text = "Record not filled: " + current.missingField + " is missing. Continue anyway?";
                SwingUtilities.invokeLater(() -> {
                    if (ask(this, text, "Yes", "No").equals("Yes") && current != null) {
                        reverting = true;
                        tabs.setSelectedIndex(t);
                        reverting = false;
                        enterTab(t);
                    }
                });
                return;
            }
            enterTab(t);
        }

        void enterTab(int t) {
            prevTab = t;
            SwingUtilities.invokeLater(() -> {
                maybeSessionWarning(this);
                if (current == null) return;
                logEvent("tab", "proc_no", current.procNo, "tab", TAB_NAMES[t]);
                showTab(t);
            });
        }

        void showTab(int t) {
            Row r = current;
            String[][] pairs = switch (t) {
                case 0 -> new String[][] {{"Patient", r.patientName}, {"MRN", r.mrn}, {"Date of birth", r.dob},
                    {"Sex", r.sex}, {"Procedure", r.procedure}};
                case 1 -> new String[][] {{"Procedure", r.procedure}, {"Date", r.procDate}, {"Cardiologist", r.cardiologist},
                    {"Missing", r.missingField.isEmpty() ? "-" : r.missingField}};
                case 2 -> new String[][] {{"LVEF", r.lvef + " %"}, {"Aortic pressure", r.aoPressure + " mmHg"},
                    {"LVEDP", r.lvEdp + " mmHg"}, {"Cardiac output", r.cardiacOutput + " L/min"}};
                case 3 -> {
                    String[] m = r.medications.split(";");
                    String[][] out = new String[m.length][];
                    for (int k = 0; k < m.length; k++) out[k] = new String[] {"Medication " + (k + 1), m[k]};
                    yield out;
                }
                default -> new String[][] {{"Report status", "Y".equals(r.signedFlag) ? "signed" : "DRAFT (unsigned)"}};
            };
            JPanel body = tabBodies[t];
            body.removeAll();
            JPanel form = new JPanel(new GridBagLayout());
            GridBagConstraints c = new GridBagConstraints();
            c.insets = new Insets(3, 6, 3, 18);
            c.anchor = GridBagConstraints.WEST;
            for (int k = 0; k < pairs.length; k++) {
                c.gridy = k; c.gridx = 0; form.add(new JLabel(pairs[k][0]), c);
                c.gridx = 1; form.add(new JLabel(pairs[k][1]), c);
            }
            JPanel col = new JPanel();
            col.setLayout(new BoxLayout(col, BoxLayout.Y_AXIS));
            form.setAlignmentX(Component.LEFT_ALIGNMENT);
            col.add(form);
            if (t == REPORTS_TAB) {
                JLabel docs = new JLabel("Documents");
                docs.setFont(docs.getFont().deriveFont(Font.BOLD));
                docs.setAlignmentX(Component.LEFT_ALIGNMENT);
                col.add(Box.createVerticalStrut(8));
                col.add(docs);
                JList<String> list = new JList<>(new String[] {"Catheterisation report " + r.procNo,
                    "Haemodynamic tracing", "Consent form"});
                list.setSelectedIndex(0);
                JScrollPane sp = new JScrollPane(list);
                sp.setAlignmentX(Component.LEFT_ALIGNMENT);
                sp.setMaximumSize(new Dimension(340, 80));
                col.add(sp);
                col.add(Box.createVerticalStrut(8));
                JButton exp = new JButton("Export PDF...");
                exp.setAlignmentX(Component.LEFT_ALIGNMENT);
                exp.addActionListener(e -> exportPdf());
                col.add(exp);
            }
            body.add(col, BorderLayout.NORTH);
            body.revalidate();
            body.repaint();
        }

        void exportPdf() {
            Row r = current;
            if (r == null || prevTab != REPORTS_TAB) {
                setStatus("Open a record's Reports tab to export.");
                return;
            }
            if (!"Y".equals(r.signedFlag) && !ask(this, "Unsigned report. Export a draft copy?", "Yes", "No").equals("Yes")) return;
            maybeSessionWarning(this);
            File docs = new File(System.getProperty("user.home"), "Documents");
            JFileChooser fc = new JFileChooser(docs);
            fc.setDialogTitle("Save report as");
            fc.setSelectedFile(new File(docs, r.procNo + "_cath_report.pdf"));
            if (fc.showSaveDialog(this) != JFileChooser.APPROVE_OPTION) {
                logEvent("save_cancel", "proc_no", r.procNo);
                return;
            }
            File out = fc.getSelectedFile();
            if (!out.getName().toLowerCase().endsWith(".pdf")) out = new File(out.getPath() + ".pdf");
            if (out.exists() && !ask(this, out.getName() + " already exists. Replace it?", "Yes", "No").equals("Yes")) {
                logEvent("save_cancel", "proc_no", r.procNo);
                return;
            }
            try {
                byte[] pdf = makePdf(r);
                Files.createDirectories(out.toPath().toAbsolutePath().getParent());
                Path tmp = Files.createTempFile(out.toPath().toAbsolutePath().getParent(), ".cardiosys", ".tmp");
                Files.write(tmp, pdf);
                Files.move(tmp, out.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
                logEvent("saved", "proc_no", r.procNo, "path", out.getAbsolutePath(), "bytes", String.valueOf(pdf.length));
                setStatus("Saved " + out.getAbsolutePath());
            } catch (IOException e) {
                ask(this, "Could not save the file: " + e.getMessage(), "OK");
            }
        }

        void goHome() {
            if (current == null) return;
            logEvent("home");
            current = null;
            procBox.setText("");
            cards.show(center, "home");
            setStatus("Ready.");
            procBox.requestFocusInWindow();
        }
    }

    public static void main(String[] args) throws Exception {
        parseArgs(args);
        // --no-jab: this process loads no assistive technology, whatever ~/.accessibility.properties
        // says, so it stands in for a PC where the Access Bridge was never enabled. Must run before
        // the AWT toolkit starts.
        if (noJab) System.setProperty("javax.accessibility.assistive_technologies", "");
        Path root = findRoot();
        if (dataPath == null && root != null) dataPath = root.resolve("data/procedures.csv").toString();
        logEvent("start", "seed", String.valueOf(seed), "chaos", String.format(Locale.ROOT, "%.3f", chaos),
            "build", KIND, "pid", String.valueOf(ProcessHandle.current().pid()),
            "jab", noJab ? "off" : "per-user setting");
        if (dataPath == null || !load(dataPath)) {
            JOptionPane.showMessageDialog(null, "Could not load the procedure list (data/procedures.csv).", CAPTION,
                JOptionPane.ERROR_MESSAGE);
            System.exit(1);
        }
        SwingUtilities.invokeAndWait(() -> {
            try { UIManager.setLookAndFeel(UIManager.getSystemLookAndFeelClassName()); } catch (Exception ignored) { }
            showLogin(() -> showSplash(() -> {
                Main m = new Main(root);
                m.setVisible(true);
                m.toFront();
                m.procBox.requestFocusInWindow();
            }));
        });
    }
}
