using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using Windows.Graphics.Capture;
using Forms = System.Windows.Forms;

sealed class App : Window
{
    readonly ComboBox devices = new() { IsEditable = true };
    readonly ComboBox quality = new() { ItemsSource = new[] { "Économie · 720p30 · 2 Mbit/s", "Normal · 720p30 · 4 Mbit/s", "Fluide · 720p60 · 6 Mbit/s" }, SelectedIndex = 1 };
    readonly ComboBox sound = new() { ItemsSource = new[]{"Son · PC uniquement","Son · TV uniquement"}, SelectedIndex = 0 };
    readonly Button source = new() { Content = "Choisir un écran ou une fenêtre…" }, share = new() { Content = "Partager" }, scan = new() { Content = "Actualiser les TV" };
    readonly TextBlock state = new() { TextWrapping = TextWrapping.Wrap }, stats = new();
    readonly Forms.NotifyIcon tray = new() { Icon = System.Drawing.SystemIcons.Application, Text = "Med Cast", Visible = true };
    GraphicsCaptureItem? item;
    CancellationTokenSource? current;
    [STAThread]
    static void Main()
    {
        try
        {
            Encoder.Check(Encoder.MFStartup());
            new Application().Run(new App());
        }
        catch (Exception ex) { MessageBox.Show(ex.Message, "Med Cast"); }
    }
    App()
    {
        Title = "Med Cast PC"; Width = 490; SizeToContent = SizeToContent.Height; WindowStartupLocation = WindowStartupLocation.CenterScreen;
        var box = new StackPanel { Margin = new Thickness(24) };
        Content = box;
        foreach (var el in new FrameworkElement[]{
   new TextBlock{Text="Med Cast",FontSize=30,FontWeight=FontWeights.SemiBold},
   new TextBlock{Text="TV détectée ou adresse IPv4"},devices,scan,source,quality,sound,share,state,
   new Expander{Header="Statistiques",Content=stats,IsExpanded=true}
  })
        {
            el.Margin = new Thickness(0, 5, 0, 5); if (el is Control c) c.Padding = new Thickness(8); box.Children.Add(el);
        }
        Loaded += async (_, _) => await Discover();
        scan.Click += async (_, _) => await Discover();
        source.Click += async (_, _) => await Pick();
        share.Click += async (_, _) => await Toggle();
        tray.DoubleClick += (_, _) => { Show(); WindowState = WindowState.Normal; Activate(); };
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Afficher", null, (_, _) => { Show(); WindowState = WindowState.Normal; Activate(); });
        menu.Items.Add("Arrêter", null, (_, _) => current?.Cancel());
        menu.Items.Add("Quitter", null, (_, _) => Close()); tray.ContextMenuStrip = menu;
        StateChanged += (_, _) => { if (WindowState == WindowState.Minimized) Hide(); };
        Closed += (_, _) => { current?.Cancel(); tray.Dispose(); };
    }
    async Task Discover()
    {
        scan.IsEnabled = false;
        try
        {
            using var udp = new UdpClient(0) { EnableBroadcast = true };
            using var timer = new CancellationTokenSource(1800);
            devices.Items.Clear();
            await udp.SendAsync("MEDCAST1"u8.ToArray(), 8, new IPEndPoint(IPAddress.Broadcast, 47770));
            while (true)
            {
                var p = await udp.ReceiveAsync(timer.Token);
                var name = Encoding.UTF8.GetString(p.Buffer);
                if (!name.StartsWith("MEDCAST1 ") || name.Length > 128) continue;
                var entry = p.RemoteEndPoint.Address + "  " + name[9..];
                if (!devices.Items.Contains(entry)) devices.Items.Add(entry);
                if (string.IsNullOrEmpty(devices.Text)) devices.SelectedIndex = 0;
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception ex) { state.Text = ex.Message; }
        finally { scan.IsEnabled = current == null; }
    }
    async Task<bool> Pick()
    {
        try
        {
            var picker = new GraphicsCapturePicker();
            WinRT.Interop.InitializeWithWindow.Initialize(picker, new WindowInteropHelper(this).Handle);
            var picked = await picker.PickSingleItemAsync();
            if (picked == null) return false;
            item = picked; source.Content = item.DisplayName;
            picked.Closed += (sender, _) => Dispatcher.InvokeAsync(() => { if (item == sender) { current?.Cancel(); item = null; source.Content = "Choisir une source…"; } });
            return true;
        }
        catch (Exception ex) { state.Text = ex.Message; return false; }
    }
    string Pin() => Dispatcher.Invoke(() =>
    {
        var input = new TextBox { MaxLength = 4, FontSize = 24, Margin = new Thickness(12) };
        var ok = new Button { Content = "Jumeler", IsDefault = true, Margin = new Thickness(12), Height = 34 };
        var prompt = new Window { Owner = this, Title = "Code à 4 chiffres de la TV", Width = 300, SizeToContent = SizeToContent.Height, WindowStartupLocation = WindowStartupLocation.CenterOwner, Content = new StackPanel { Children = { input, ok } } };
        ok.Click += (_, _) => prompt.DialogResult = true;
        prompt.Loaded += (_, _) => input.Focus();
        return prompt.ShowDialog() == true ? input.Text : "";
    });
    async Task Toggle()
    {
        if (current != null) { current.Cancel(); return; }
        if (item == null && !await Pick()) return;
        using var cancel = new CancellationTokenSource(); current = cancel;
        scan.IsEnabled = source.IsEnabled = quality.IsEnabled = sound.IsEnabled = devices.IsEnabled = false;
        share.Content = "Arrêter"; state.Text = "Connexion…"; stats.Text = "";
        try
        {
            var ip = Pair.Local(devices.Text.Trim().Split(' ')[0]);
            int preset = quality.SelectedIndex; bool audio = sound.SelectedIndex == 1;
            var selected = item!;
            await Task.Run(() => Run(ip, selected, preset, audio, cancel.Token));
        }
        catch (Exception ex) { state.Text = cancel.IsCancellationRequested ? "Partage arrêté" : ex.Message; }
        finally
        {
            current = null; share.Content = "Partager";
            scan.IsEnabled = source.IsEnabled = quality.IsEnabled = sound.IsEnabled = devices.IsEnabled = true;
        }
    }
    void Run(IPAddress ip, GraphicsCaptureItem target, int preset, bool audio, CancellationToken token)
    {
        using var client = new TcpClient { NoDelay = true, ReceiveTimeout = 6000, SendTimeout = 2500 };
        using var registration = token.Register(client.Dispose);
        client.ConnectAsync(ip, 47771, token).AsTask().WaitAsync(TimeSpan.FromSeconds(6)).GetAwaiter().GetResult();
        using var s = client.GetStream();
        Pair.Open(s, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MedCast"), Pin);
        token.ThrowIfCancellationRequested();
        using var route = audio ? new AudioRoute() : null;
        using var restore = token.Register(() => route?.Restore());
        int bits = (preset + 1) * 2000000, fps = preset == 2 ? 60 : 30, height = 720, rtt = 0, bad = 0;
        while (true)
        {
            token.ThrowIfCancellationRequested();
            Wire.Text(s, height.ToString());
            using var capture = new Capture(s, target, height, fps, bits, audio);
            Dispatcher.Invoke(() => state.Text = $"En direct · {height}p{fps} · {bits / 1e6:F1} Mbit/s");
            var elapsed = Stopwatch.StartNew();
            while (true)
            {
                if (token.WaitHandle.WaitOne(1000)) token.ThrowIfCancellationRequested();
                route?.Verify();
                if (capture.Error != null) throw capture.Error;
                var watch = Stopwatch.StartNew();
                Wire.Text(s, "PING " + rtt);
                var values = Wire.Read(s, out _).Split(' ').Select(int.Parse).ToArray();
                rtt = (int)watch.ElapsedMilliseconds;
                var dt = elapsed.Elapsed.TotalSeconds; elapsed.Restart();
                Dispatcher.Invoke(() => stats.Text = $"{values[0] / dt:F1} i/s · {values[1] * 8e-6 / dt:F2} Mbit/s · RTT {rtt} ms · {values[2]} perdues");
                bad = rtt > 120 || values[2] > 1 || values[3] > 45 ? bad + 1 : 0;
                if (bad < 2) continue;
                bad = 0;
                if (bits > 1500000) bits = Math.Max(1500000, bits * 2 / 3);
                else if (height == 720) { height = 540; bits = 1200000; }
                else continue;
                break;
            }
        }
    }
}
