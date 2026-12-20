# CardioSys in Microsoft Access

CardioSys as an **Access database application**: bound forms, a tab control, VBA event code,
a report exported to PDF and `MsgBox` prompts, run in the free **Microsoft 365 Access Runtime**.
Synthetic data only (from [../data/procedures.csv](../data/procedures.csv)).

| Part | Access object | What UIA sees |
|---|---|---|
| Sign in | pop-up modal form `frmLogin` | Edits "User ID" and "Password", Button "Log in" |
| Loading | pop-up form `frmLoading` on a timer | Its caption only |
| Home | form `frmHome` in the main window | Edit "Procedure no.", Buttons Search and Open, a list box whose rows are ListItems |
| Record | form `frmRecord`, bound to the `procedures` table | A Text banner, a Tab named "tabRec" with no TabItems, and the current page's Edits with their values |
| Reports | list box and Export PDF button on the last page | ListItems for the documents, a Button |
| Report | `rptCath`, written by `DoCmd.OutputTo` as PDF | (not on screen) |
| Prompts | VBA `MsgBox` | `#32770` dialogs titled "CardioSys" |
| Save As | `GetSaveFileNameW` called from VBA | The standard `#32770` "Save report as" |

## What the robot meets

- **A text box takes no UIA SetValue,** and UIA SetFocus does not move Access's focus. The
  adapter clicks the box with the mouse and types; it reads the text back through UIA.
- **A value is committed only when the focus leaves the box.** The VBA reads the control's
  value, so the adapter clicks Log in and Search with the mouse (an Invoke would leave the
  typed text uncommitted).
- **A control's name changes with the focus.** The focused control is named
  `Detail Section, <name>` (list rows always are), so the adapter matches names with or
  without that prefix.
- **The tab control has no TabItems and refuses SetValue.** Its Value is the current page's
  caption, and only the current page is in the tree. The adapter reads the tab strip by OCR and
  clicks the page caption where OCR found it, then checks the Tab's Value and the page.
- **Ctrl+A selects all records,** not the text in the box, so the adapter clears a box with
  End and Shift+Home.
- **Access shows a "Printing" `#32770`** (Cancel only) while it writes the PDF. It closes by
  itself and is not a prompt, so the runner leaves it alone.

## Install and build

1. Install the **Microsoft 365 Access Runtime**, 64-bit, Click-to-Run (free from Microsoft; it
   needs admin and joins the existing Click-to-Run Office). It has no Design view, so the
   database is generated, not drawn.
2. Add `stress\access\build\` as an Access **Trusted Location**. Otherwise Access shows its
   Security Notice and the VBA does not run.
3. Build:

   ```
   powershell -ExecutionPolicy Bypass -File stress\access\build.ps1
   ```

   This writes `build\CardioSys.accdb` in about 10 s. The table is made with ADOX; the forms,
   the report and the AutoExec macro are written as Access's own text format and loaded with
   `Application.LoadFromText`; the code comes from [src/modCardio.bas](src/modCardio.bas).
   The adapter builds the database itself if it is missing.

Build notes (each cost a failed build):
- In the text format a string's `"` is written `\"`, as `SaveAsText` writes it. `""` ends the
  string, and the report then asked for an "Enter Parameter Value".
- Modules load from ANSI text, forms and reports from UTF-16.
- `Quit` over COM hangs the runtime; the build closes Access through its main window.
- `LoadFromText` leaves a value-list box as Table/Query, so `HomeTimer` sets `RowSourceType`
  at run time, and reads the row with `.Column(0)` (the box's Value is another column).
- An unhandled VBA error ends the runtime, so every entry point traps its errors and logs them.

## Run

```
Rscript stress/run_stress.R access 9 --direct --fast --chaos 0.2 --seed 11 --answer-no-once
```

The switches reach the VBA through `/cmd` (`chaos=0.2;seed=11;fast`). The adapter is
[../R/access.R](../R/access.R). It acts through UIA and the mouse, and checks every record
page by OCR: the page's field names and the patient's own values must read.

To remove the trusted location afterwards:

```
Remove-Item 'HKCU:\Software\Microsoft\Office\16.0\Access\Security\Trusted Locations\CardioSysStress'
```
