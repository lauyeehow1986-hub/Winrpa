// The Angiogram tab: an ActiveX control (Windows Media Player) inside a WinForms page. The player
// is a windowed control of its own in the middle of the managed window, so its buttons come from a
// different accessibility provider than everything around it. It logs "angiogram" events from the
// control's own PlayStateChange, so a test can check that the video really played.
// The video is drawn here: a synthetic vessel tree with contrast running through it.

using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Windows.Forms;
using AxWMPLib;

namespace CardioSysWinForms
{
    static class AngiogramView
    {
        public const int Tab = 5;
        static AxWindowsMediaPlayer player;

        public static void Show(TabPage page, ProcRow r)
        {
            player = new AxWindowsMediaPlayer();
            ((System.ComponentModel.ISupportInitialize)player).BeginInit();
            player.Name = "angiogramPlayer";
            player.Dock = DockStyle.Fill;
            page.Controls.Add(player);
            ((System.ComponentModel.ISupportInitialize)player).EndInit();
            player.settings.autoStart = false;
            player.enableContextMenu = false;
            player.PlayStateChange += (s, e) =>
            {
                string state = e.newState == 1 ? "stopped" : e.newState == 2 ? "paused" : e.newState == 3 ? "playing"
                             : e.newState == 8 ? "ended" : null;
                if (state != null) Log.Event("angiogram", "proc_no", r.ProcNo, "state", state);
            };
            player.URL = Video();
        }

        public static void Close()
        {
            if (player == null) return;
            var p = player;
            player = null;
            try { p.Ctlcontrols.stop(); p.close(); } catch { }
            if (p.Parent != null) p.Parent.Controls.Remove(p);
            p.Dispose();
        }

        // An uncompressed AVI: 4 seconds, 320 x 240, 10 frames a second. Written once.
        static string Video()
        {
            string path = Path.Combine(Path.GetTempPath(), "cardiosys", "angiogram.avi");
            if (File.Exists(path)) return path;
            const int w = 320, h = 240, fps = 10, frames = 40, size = w * h * 3;
            using (var f = new BinaryWriter(File.Create(path)))
            {
                Action<string> cc = s => { foreach (char c in s) f.Write((byte)c); };
                int movi = 4 + frames * (8 + size), idx = frames * 16;
                cc("RIFF"); f.Write(4 + (8 + 4 + 64 + 124) + (8 + movi) + (8 + idx)); cc("AVI ");
                cc("LIST"); f.Write(4 + 64 + 124); cc("hdrl");
                cc("avih"); f.Write(56);
                foreach (int v in new[] { 1000000 / fps, size * fps, 0, 0x10, frames, 0, 1, size, w, h, 0, 0, 0, 0 }) f.Write(v);
                cc("LIST"); f.Write(4 + 64 + 48); cc("strl");
                cc("strh"); f.Write(56); cc("vids"); cc("DIB ");
                foreach (int v in new[] { 0, 0, 0, 1, fps, 0, frames, size, -1, 0, 0, w | (h << 16) }) f.Write(v);
                cc("strf"); f.Write(40);
                foreach (int v in new[] { 40, w, h, 1 | (24 << 16), 0, size, 0, 0, 0, 0 }) f.Write(v);
                cc("LIST"); f.Write(movi); cc("movi");
                var buf = new byte[size];
                for (int i = 0; i < frames; i++)
                {
                    using (var bmp = new Bitmap(w, h, PixelFormat.Format24bppRgb))
                    {
                        Draw(bmp, i / (float)frames);
                        bmp.RotateFlip(RotateFlipType.RotateNoneFlipY); // AVI frames are bottom-up
                        var d = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, buf, 0, size);
                        bmp.UnlockBits(d);
                    }
                    cc("00db"); f.Write(size); f.Write(buf);
                }
                cc("idx1"); f.Write(idx);
                for (int i = 0; i < frames; i++) { cc("00db"); f.Write(0x10); f.Write(4 + i * (8 + size)); f.Write(size); }
            }
            return path;
        }

        static void Draw(Bitmap bmp, float t)
        {
            using (var g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(Color.FromArgb(176, 176, 176));
                float beat = (float)(6 * Math.Sin(t * 8 * Math.PI));
                var left = new[] { new PointF(60, 40), new PointF(120, 70 + beat), new PointF(170, 130 + beat), new PointF(210, 215) };
                var right = new[] { new PointF(110, 62 + beat), new PointF(180, 66 + beat), new PointF(250, 110 + beat), new PointF(285, 190) };
                int dark = (int)(150 * Math.Min(1, t * 3));
                using (var pen = new Pen(Color.FromArgb(176 - dark, 176 - dark, 176 - dark), 7)) { g.DrawCurve(pen, left); g.DrawCurve(pen, right); }
                g.DrawString("SYNTHETIC", SystemFonts.DefaultFont, Brushes.White, 6, 222);
            }
        }
    }
}
