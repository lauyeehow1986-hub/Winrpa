// CardioSys — JavaFX build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the other builds (see ../DESIGN.md), written the way a
// typical JavaFX line-of-business app is. What it gives winrpa that the other builds don't:
//   - JavaFX draws every control itself (Prism), but unlike Swing it has its own UI Automation
//     provider (com.sun.glass.ui.win.WinAccessible), so the controls are there over UIA.
//   - Every node's AutomationId is "JavaFX" + a counter that runs for the whole process, and
//     Node.setId() does not change it. The id follows creation order, so a selector on it does not
//     survive a rebuilt dialog. Names, control types and the tree are what a robot can rely on.
//   - The session warning is one Alert object, shown again each time; every other prompt is a
//     new Alert. Alerts are JavaFX stages titled "CardioSys", not #32770 message boxes.
//   - Save As is FileChooser, which on Windows is the shell's common dialog.
//   - The worklist is a virtualised TableView of --rows rows (default 2000); search selects
//     and scrolls to the row.
//
// Build: build.cmd (JDK 25 javac against the OpenJFX SDK; see README.md)
// Run:   javaw --module-path <sdk>\lib --add-modules javafx.controls -cp build\classes CardioSysFX
//          [--chaos 0.2] [--seed N] [--fast] [--rows 2000] [--data path]
// Log:   %TEMP%\cardiosys\javafx-events.jsonl
// All data is synthetic. This is a test target, not medical software.

import java.io.File;
import java.io.IOException;
import java.net.URISyntaxException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.function.Function;
import javafx.application.Application;
import javafx.application.Platform;
import javafx.animation.PauseTransition;
import javafx.beans.property.ReadOnlyStringWrapper;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.Group;
import javafx.scene.Node;
import javafx.scene.Scene;
import javafx.scene.control.*;
import javafx.scene.layout.*;
import javafx.scene.paint.Color;
import javafx.scene.shape.Polygon;
import javafx.scene.shape.Rectangle;
import javafx.scene.text.Font;
import javafx.scene.text.FontWeight;
import javafx.stage.FileChooser;
import javafx.stage.Stage;
import javafx.stage.StageStyle;
import javafx.stage.Window;
import javafx.util.Duration;

public class CardioSysFX extends Application {
    static final String KIND = "javafx";
    static final String TITLE = "CardioSys — JavaFX";
    static final String SIGN_IN = "CardioSys — Sign in";
    static final String CAPTION = "CardioSys";
    static final String[] TAB_NAMES = {"Summary", "Procedure", "Haemodynamics", "Medications", "Reports"};
    static final int MEDS_TAB = 3, REPORTS_TAB = 4;

    // ---- options ---------------------------------------------------------------------------
    static double chaos = 0.2;
    static long seed = System.currentTimeMillis() & 0x7FFFFFFF;
    static boolean fast = false;
    static int rows = 2000;
    static String dataPath = null;
    static Random rng;

    static Path findRoot() {
        try {
            Path dir = Paths.get(CardioSysFX.class.getProtectionDomain().getCodeSource().getLocation().toURI());
            for (int i = 0; i < 8 && dir != null; i++) {
                if (Files.exists(dir.resolve("data/procedures.csv"))) return dir;
                if (Files.exists(dir.resolve("stress/data/procedures.csv"))) return dir.resolve("stress");
                dir = dir.getParent();
            }
        } catch (URISyntaxException | SecurityException ignored) { }
        return null;
    }

    static void parseArgs(List<String> a) {
        for (int i = 0; i < a.size(); i++) {
            String n = i + 1 < a.size() ? a.get(i + 1) : null;
            switch (a.get(i)) {
                case "--chaos" -> { if (n != null) { chaos = Double.parseDouble(n); i++; } }
                case "--seed" -> { if (n != null) { seed = Long.parseLong(n); i++; } }
                case "--rows" -> { if (n != null) { rows = Integer.parseInt(n); i++; } }
                case "--data" -> { if (n != null) { dataPath = n; i++; } }
                case "--fast" -> fast = true;
                default -> { }
            }
        }
        chaos = Math.max(0, Math.min(1, chaos));
        rng = new Random(seed);
    }

    // ---- event log: one JSON object per line in %TEMP%\cardiosys\javafx-events.jsonl ----------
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
                Function<String, String> g = k -> {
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
        } catch (IOException | RuntimeException e) {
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
        Function<String, String> pesc = s -> {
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
    static final ButtonType OK = new ButtonType("OK", ButtonBar.ButtonData.OK_DONE);
    static final ButtonType YES = new ButtonType("Yes", ButtonBar.ButtonData.YES);
    static final ButtonType NO = new ButtonType("No", ButtonBar.ButtonData.NO);
    static Alert sessionAlert; // the one Alert object the session warning reuses

    static Alert newAlert(Window owner, String text, String... buttons) {
        List<ButtonType> types = new ArrayList<>();
        for (String b : buttons) types.add(switch (b) { case "Yes" -> YES; case "No" -> NO; default -> OK; });
        Alert.AlertType type = buttons.length > 1 ? Alert.AlertType.CONFIRMATION
            : text.startsWith("Session") ? Alert.AlertType.INFORMATION : Alert.AlertType.WARNING;
        Alert a = new Alert(type, text, types.toArray(new ButtonType[0]));
        a.setTitle(CAPTION);
        a.setHeaderText(null);
        if (owner != null) a.initOwner(owner);
        return a;
    }

    // An Alert, logged like the other builds' message boxes. Returns the button text.
    static String ask(Window owner, String text, String... buttons) {
        logEvent("dialog", "text", text, "kind", "alert");
        Alert a;
        if (text.startsWith("Session")) {
            if (sessionAlert == null) sessionAlert = newAlert(owner, text, buttons);
            a = sessionAlert;
        } else {
            a = newAlert(owner, text, buttons);
        }
        Optional<ButtonType> r = a.showAndWait();
        String answer = r.map(ButtonType::getText).orElse(buttons.length > 1 ? "No" : "OK");
        logEvent("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    static void maybeSessionWarning(Window owner) {
        if (chaos > 0 && rng.nextDouble() < chaos) ask(owner, "Session will expire in 5 minutes.", "OK");
    }

    static void later(double ms, Runnable r) {
        // showAndWait is not allowed inside an animation's handler, so the work runs after it.
        PauseTransition p = new PauseTransition(Duration.millis(ms));
        p.setOnFinished(e -> Platform.runLater(r));
        p.play();
    }

    // ---- the Home icon: a gold house with a brown door, graphic only (no text) -------------
    static Node homeIcon() {
        Polygon roof = new Polygon(12, 1, 23, 11, 1, 11);
        roof.setFill(Color.rgb(242, 191, 51));
        Rectangle body = new Rectangle(5, 11, 14, 11);
        body.setFill(Color.rgb(242, 191, 51));
        Rectangle door = new Rectangle(10, 15, 4, 7);
        door.setFill(Color.rgb(89, 51, 26));
        return new Group(roof, body, door);
    }

    // ---- login and splash ------------------------------------------------------------------
    static void showLogin(Runnable onOk) {
        Stage s = new Stage();
        s.setTitle(SIGN_IN);
        TextField user = new TextField();
        user.setPrefColumnCount(18);
        PasswordField pass = new PasswordField();
        pass.setPrefColumnCount(18);
        Button login = new Button("Log in");
        login.setDefaultButton(true);
        Label title = new Label("CardioSys");
        title.setFont(Font.font(null, FontWeight.BOLD, 20));
        Label lu = new Label("User name");
        lu.setLabelFor(user);
        Label lp = new Label("Password");
        lp.setLabelFor(pass);
        GridPane g = new GridPane();
        g.setHgap(8);
        g.setVgap(8);
        g.setPadding(new Insets(24));
        g.add(title, 0, 0, 2, 1);
        g.add(new Label("Cardiology information system (synthetic test data)"), 0, 1, 2, 1);
        g.add(lu, 0, 2);
        g.add(user, 1, 2);
        g.add(lp, 0, 3);
        g.add(pass, 1, 3);
        HBox bb = new HBox(login);
        bb.setAlignment(Pos.CENTER_RIGHT);
        g.add(bb, 1, 4);
        login.setOnAction(e -> {
            String u = user.getText().trim();
            if (u.equals("cardio1") && pass.getText().equals("Test-1234")) { // synthetic test account
                logEvent("login_ok", "user", u);
                s.close();
                onOk.run();
            } else {
                logEvent("login_fail", "user", u);
                pass.clear();
                ask(s, "Invalid user ID or password.", "OK");
                pass.requestFocus();
            }
        });
        s.setOnCloseRequest(e -> { Platform.exit(); System.exit(0); });
        s.setScene(new Scene(g));
        s.show();
        user.requestFocus();
    }

    static void showSplash(Runnable then) {
        Stage w = new Stage(StageStyle.UNDECORATED);
        Label t = new Label("CardioSys");
        t.setFont(Font.font(null, FontWeight.BOLD, 20));
        ProgressBar bar = new ProgressBar();
        bar.setPrefWidth(360);
        VBox p = new VBox(10, t, new Label("Loading worklist ..."), bar);
        p.setPadding(new Insets(24));
        p.setStyle("-fx-border-color: steelblue; -fx-border-width: 2;");
        w.setScene(new Scene(p, 420, 150));
        w.show();
        later(fast ? 200 : 1500 + rng.nextInt(2500), () -> { w.close(); then.run(); });
    }

    // ---- main window -----------------------------------------------------------------------
    static final class Main {
        final Stage stage = new Stage();
        final StackPane center = new StackPane();
        final BorderPane homePane = new BorderPane();
        final BorderPane recordPane = new BorderPane();
        final TextField procBox = new TextField();
        final Button searchBtn = new Button("Search");
        final Button openBtn = new Button("Open");
        final TableView<Row> grid = new TableView<>();
        final Label status = new Label(" ");
        final Label header = new Label(" ");
        final TabPane tabs = new TabPane();
        final VBox[] tabBodies = new VBox[TAB_NAMES.length];
        Row current = null;
        int foundIndex = -1;
        int prevTab = 0;
        boolean reverting = false;
        String pendingQuery = null;

        Main() {
            stage.setTitle(TITLE);

            MenuItem exit = new MenuItem("Exit");
            exit.setOnAction(e -> stage.close());
            Menu file = new Menu("_File", null, exit);
            MenuItem print = new MenuItem("Print...");
            print.setDisable(true);
            MenuItem export = new MenuItem("Export PDF...");
            export.setOnAction(e -> exportPdf());
            Menu actions = new Menu("_Actions", null, print, export);
            MenuBar mb = new MenuBar(file, actions);

            Button home = new Button();
            home.setGraphic(homeIcon());
            home.setTooltip(new Tooltip("Home"));
            home.setFocusTraversable(false);
            home.setOnAction(e -> goHome());
            Label brand = new Label("CardioSys");
            brand.setFont(Font.font(null, FontWeight.BOLD, 13));
            ToolBar bar = new ToolBar(home, new Separator(), brand);

            buildHome();
            buildRecord();
            center.getChildren().addAll(homePane, recordPane);
            showCard(false);
            status.setPadding(new Insets(4, 8, 4, 8));

            BorderPane root = new BorderPane();
            root.setTop(new VBox(mb, bar));
            root.setCenter(center);
            root.setBottom(status);
            stage.setScene(new Scene(root, 1000, 680));
            stage.setOnCloseRequest(e -> { Platform.exit(); System.exit(0); });
            setStatus("Ready.");
        }

        void showCard(boolean record) {
            homePane.setVisible(!record);
            recordPane.setVisible(record);
        }

        void buildHome() {
            homePane.setPadding(new Insets(12, 16, 12, 16));
            Label h = new Label("Procedure search");
            h.setFont(Font.font(null, FontWeight.BOLD, 16));
            Label lab = new Label("Procedure no.");
            lab.setLabelFor(procBox);
            procBox.setPrefColumnCount(14);
            HBox row = new HBox(8, lab, procBox, searchBtn);
            row.setAlignment(Pos.CENTER_LEFT);
            row.setPadding(new Insets(4, 0, 8, 0));
            searchBtn.setOnAction(e -> doSearch());
            procBox.setOnAction(e -> doSearch());
            homePane.setTop(new VBox(4, h, row));

            String[] heads = {"Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"};
            List<Function<Row, String>> getters = List.of(r -> r.procNo, r -> r.mrn, r -> r.patientName,
                r -> r.procedure, r -> r.procDate, r -> r.cardiologist);
            for (int i = 0; i < heads.length; i++) {
                Function<Row, String> get = getters.get(i);
                TableColumn<Row, String> c = new TableColumn<>(heads[i]);
                c.setCellValueFactory(cd -> new ReadOnlyStringWrapper(get.apply(cd.getValue())));
                c.setPrefWidth(i == 2 || i == 3 ? 190 : 130);
                c.setSortable(false);
                grid.getColumns().add(c);
            }
            grid.getItems().addAll(worklist);
            grid.getSelectionModel().setSelectionMode(SelectionMode.SINGLE);
            grid.getSelectionModel().selectedIndexProperty().addListener((o, a, b) -> {
                int i = b.intValue();
                foundIndex = i;
                openBtn.setDisable(i < 0 || worklist.get(i).filler);
            });
            grid.setRowFactory(tv -> {
                TableRow<Row> tr = new TableRow<>();
                tr.setOnMouseClicked(e -> { if (e.getClickCount() == 2 && !tr.isEmpty()) openFound(); });
                return tr;
            });
            homePane.setCenter(grid);
            openBtn.setDisable(true);
            openBtn.setOnAction(e -> openFound());
            HBox south = new HBox(openBtn);
            south.setPadding(new Insets(8, 0, 0, 0));
            homePane.setBottom(south);
        }

        void buildRecord() {
            recordPane.setPadding(new Insets(12, 16, 12, 16));
            header.setFont(Font.font(null, FontWeight.BOLD, 15));
            header.setPadding(new Insets(0, 0, 8, 0));
            recordPane.setTop(header);
            tabs.setTabClosingPolicy(TabPane.TabClosingPolicy.UNAVAILABLE);
            for (int i = 0; i < TAB_NAMES.length; i++) {
                tabBodies[i] = new VBox(8);
                tabBodies[i].setPadding(new Insets(10));
                tabs.getTabs().add(new Tab(TAB_NAMES[i], tabBodies[i]));
            }
            tabs.getSelectionModel().selectedIndexProperty().addListener((o, a, b) -> onTab(b.intValue()));
            recordPane.setCenter(tabs);
        }

        void setStatus(String s) { status.setText(s); }

        void doSearch() {
            String q = procBox.getText().trim().toUpperCase();
            if (q.isEmpty() || searchBtn.isDisabled()) return;
            logEvent("search", "proc_no", q);
            setStatus("Searching ...");
            searchBtn.setDisable(true);
            pendingQuery = q;
            later(fast ? 50 : 300 + rng.nextInt(900), this::finishSearch);
        }

        void finishSearch() {
            searchBtn.setDisable(false);
            int idx = -1;
            for (int i = 0; i < worklist.size(); i++) {
                Row r = worklist.get(i);
                if (!r.filler && r.procNo.equalsIgnoreCase(pendingQuery)) { idx = i; break; }
            }
            if (idx < 0) {
                setStatus("No match.");
                ask(stage, "No procedure found for " + pendingQuery + ".", "OK");
                procBox.requestFocus();
                return;
            }
            grid.getSelectionModel().clearAndSelect(idx);
            grid.scrollTo(Math.max(0, idx - 2));
            setStatus("Found " + worklist.get(idx).procNo + " at row " + (idx + 1) + ". Open it.");
        }

        void openFound() {
            if (foundIndex < 0 || worklist.get(foundIndex).filler) return;
            current = worklist.get(foundIndex);
            logEvent("open", "proc_no", current.procNo);
            for (VBox b : tabBodies) b.getChildren().clear();
            header.setText(current.procNo + "  " + current.patientName + "  (" + current.mrn + ")");
            reverting = true;
            tabs.getSelectionModel().select(0);
            reverting = false;
            prevTab = 0;
            showTab(0);
            showCard(true);
            setStatus("Record open: " + current.procNo);
        }

        void onTab(int t) {
            if (reverting || current == null || t == prevTab || t < 0) return;
            if (t == REPORTS_TAB && prevTab == MEDS_TAB && !current.missingField.isEmpty()) {
                // Hold the change: go back to Medications, then ask.
                String text = "Record not filled: " + current.missingField + " is missing. Continue anyway?";
                Platform.runLater(() -> {
                    reverting = true;
                    tabs.getSelectionModel().select(MEDS_TAB);
                    reverting = false;
                    if (ask(stage, text, "Yes", "No").equals("Yes") && current != null) {
                        reverting = true;
                        tabs.getSelectionModel().select(t);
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
            Platform.runLater(() -> {
                maybeSessionWarning(stage);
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
            VBox body = tabBodies[t];
            body.getChildren().clear();
            GridPane form = new GridPane();
            form.setHgap(18);
            form.setVgap(6);
            for (int k = 0; k < pairs.length; k++) {
                form.add(new Label(pairs[k][0]), 0, k);
                form.add(new Label(pairs[k][1]), 1, k);
            }
            body.getChildren().add(form);
            if (t == REPORTS_TAB) {
                Label docs = new Label("Documents");
                docs.setFont(Font.font(null, FontWeight.BOLD, 13));
                ListView<String> list = new ListView<>();
                list.getItems().addAll("Catheterisation report " + r.procNo, "Haemodynamic tracing", "Consent form");
                list.getSelectionModel().select(0);
                list.setMaxWidth(340);
                list.setPrefHeight(80);
                Button exp = new Button("Export PDF...");
                exp.setOnAction(e -> exportPdf());
                body.getChildren().addAll(docs, list, exp);
            }
        }

        void exportPdf() {
            Row r = current;
            if (r == null || prevTab != REPORTS_TAB) {
                setStatus("Open a record's Reports tab to export.");
                return;
            }
            if (!"Y".equals(r.signedFlag) && !ask(stage, "Unsigned report. Export a draft copy?", "Yes", "No").equals("Yes")) return;
            maybeSessionWarning(stage);
            File docs = new File(System.getProperty("user.home"), "Documents");
            FileChooser fc = new FileChooser();
            fc.setTitle("Save report as");
            if (docs.isDirectory()) fc.setInitialDirectory(docs);
            fc.setInitialFileName(r.procNo + "_cath_report.pdf");
            fc.getExtensionFilters().add(new FileChooser.ExtensionFilter("PDF files", "*.pdf"));
            File out = fc.showSaveDialog(stage);
            if (out == null) {
                logEvent("save_cancel", "proc_no", r.procNo);
                return;
            }
            if (!out.getName().toLowerCase().endsWith(".pdf")) out = new File(out.getPath() + ".pdf");
            try {
                byte[] pdf = makePdf(r);
                Path dir = out.toPath().toAbsolutePath().getParent();
                Files.createDirectories(dir);
                Path tmp = Files.createTempFile(dir, ".cardiosys", ".tmp");
                Files.write(tmp, pdf);
                Files.move(tmp, out.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
                logEvent("saved", "proc_no", r.procNo, "path", out.getAbsolutePath(), "bytes", String.valueOf(pdf.length));
                setStatus("Saved " + out.getAbsolutePath());
            } catch (IOException e) {
                ask(stage, "Could not save the file: " + e.getMessage(), "OK");
            }
        }

        void goHome() {
            if (current == null) return;
            logEvent("home");
            current = null;
            procBox.clear();
            showCard(false);
            setStatus("Ready.");
            procBox.requestFocus();
        }
    }

    @Override
    public void start(Stage ignored) {
        parseArgs(getParameters().getRaw());
        Path root = findRoot();
        if (dataPath == null && root != null) dataPath = root.resolve("data/procedures.csv").toString();
        logEvent("start", "seed", String.valueOf(seed), "chaos", String.format(Locale.ROOT, "%.3f", chaos),
            "build", KIND, "pid", String.valueOf(ProcessHandle.current().pid()),
            "javafx", System.getProperty("javafx.runtime.version", "?"));
        if (dataPath == null || !load(dataPath)) {
            newAlert(null, "Could not load the procedure list (data/procedures.csv).", "OK").showAndWait();
            Platform.exit();
            return;
        }
        showLogin(() -> showSplash(() -> {
            Main m = new Main();
            m.stage.show();
            m.stage.toFront();
            m.procBox.requestFocus();
        }));
    }

    public static void main(String[] args) {
        launch(args);
    }
}
