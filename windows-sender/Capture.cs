using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Windows.Graphics.Capture;
using Windows.Graphics.DirectX;
using Windows.Graphics.DirectX.Direct3D11;
using Windows.Graphics.Imaging;
using Windows.Media;
using WinRT;
using NAudio.Wave;

sealed class Capture : IDisposable
{
    [DllImport("d3d11")] static extern int D3D11CreateDevice(nint adapter, int driver, nint software, int flags, nint levels, int count, int sdk, out nint device, out int feature, out nint context);
    [DllImport("d3d11")] static extern int CreateDirect3D11DeviceFromDXGIDevice(nint dxgi, out nint device);
    static unsafe nint Texture(IDirect3DSurface surface)
    {
        using var obj = MarshalInterface<IDirect3DSurface>.CreateMarshaler(surface);
        Guid accessId = new("a9b3d012-3df2-4ee3-b8d1-8695f457d3c1"); Encoder.Check(Marshal.QueryInterface(obj.ThisPtr, in accessId, out var access));
        try
        {
            Guid id = new("6f15aaf2-d208-4e89-9ab4-489535d34f9c"); nint texture = 0;
            Encoder.Check(((delegate* unmanaged[Stdcall]<nint, Guid*, nint*, int>)(*(nint**)access)[3])(access, &id, &texture));
            return texture;
        }
        finally { Marshal.Release(access); }
    }
    static unsafe void Protect(nint device)
    {
        Guid mtId = new("9B7E4E00-342C-4106-A19F-4F2704F689F0"); Encoder.Check(Marshal.QueryInterface(device, in mtId, out var mt));
        try { ((delegate* unmanaged[Stdcall]<nint, int, int>)(*(nint**)mt)[5])(mt, 1); }
        finally { Marshal.Release(mt); }
    }
    readonly Stream sink;
    readonly Stopwatch clock = Stopwatch.StartNew();
    readonly object gate = new();
    readonly int w, h, fps, bits;
    nint native;
    IDirect3DDevice? device;
    Direct3D11CaptureFramePool? pool;
    GraphicsCaptureSession? session;
    Encoder? video, audio;
    WasapiLoopbackCapture? loop;
    bool cpu, closed;
    long last = -10000000;
    public Exception? Error { get; private set; }
    public Capture(Stream stream, GraphicsCaptureItem item, int height, int rate, int bitrate, bool sound)
    {
        sink = stream; w = height * 16 / 9; h = height; fps = rate; bits = bitrate;
        try
        {
            Encoder.Check(D3D11CreateDevice(0, 1, 0, 0x20 | 0x800, 0, 0, 7, out native, out _, out var context));
            Marshal.Release(context); Protect(native);
            Guid dxgiId = new("54ec77fa-1377-44e6-8c32-88fd5f44c84c"); Encoder.Check(Marshal.QueryInterface(native, in dxgiId, out var dxgi));
            try
            {
                Encoder.Check(CreateDirect3D11DeviceFromDXGIDevice(dxgi, out var p));
                try { device = MarshalInterface<IDirect3DDevice>.FromAbi(p); } finally { Marshal.Release(p); }
            }
            finally { Marshal.Release(dxgi); }
            try { video = new Encoder(sink, native, w, h, fps, bits); }
            catch (COMException) { Software(); }
            pool = Direct3D11CaptureFramePool.CreateFreeThreaded(device, DirectXPixelFormat.B8G8R8A8UIntNormalized, 3, item.Size);
            session = pool.CreateCaptureSession(item);
            pool.FrameArrived += Frame;
            if (sound)
            {
                audio = new Encoder(sink, 0, 0, 0, 0, 0, true);
                loop = new WasapiLoopbackCapture { WaveFormat = new WaveFormat(48000, 16, 2) };
                loop.DataAvailable += Samples;
                loop.StartRecording();
            }
            session.StartCapture();
        }
        catch { Dispose(); throw; }
    }
    void Software()
    {
        cpu = true; video?.Dispose(); video = new Encoder(sink, 0, w, h, fps, bits);
    }
    void Samples(object? sender, WaveInEventArgs e)
    {
        lock (gate)
        {
            if (closed || e.BytesRecorded == 0) return;
            try { audio!.Write(0, e.Buffer.AsSpan(0, e.BytesRecorded), Math.Max(0, clock.Elapsed.Ticks - e.BytesRecorded * 10000000L / 192000), e.BytesRecorded); }
            catch (Exception ex) { Error = ex; sink.Dispose(); }
        }
    }
    void Frame(Direct3D11CaptureFramePool sender, object args)
    {
        lock (gate)
        {
            if (closed) return;
            try
            {
                using var f = sender.TryGetNextFrame();
                long now = clock.Elapsed.Ticks;
                if (f == null || now - last < 9800000 / fps) return;
                last = now;
                using var src = VideoFrame.CreateWithDirect3D11Surface(f.Surface);
                if (!cpu)
                {
                    try
                    {
                        using var dst = VideoFrame.CreateAsDirect3D11SurfaceBacked(DirectXPixelFormat.NV12, w, h, device);
                        src.CopyToAsync(dst).AsTask().GetAwaiter().GetResult();
                        var texture = Texture(dst.Direct3DSurface);
                        try { video!.Write(texture, default, now, w * h * 3 / 2); } finally { Marshal.Release(texture); }
                        return;
                    }
                    catch (Exception ex) when (ex is COMException or ArgumentException or NotSupportedException) { Software(); }
                }
                using var target = new VideoFrame(BitmapPixelFormat.Nv12, w, h);
                src.CopyToAsync(target).AsTask().GetAwaiter().GetResult();
                byte[] data = new byte[w * h * 3 / 2];
                target.SoftwareBitmap.CopyToBuffer(System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions.AsBuffer(data));
                video!.Write(0, data, now, data.Length);
            }
            catch (Exception ex) { Error = ex; sink.Dispose(); }
        }
    }
    public void Dispose()
    {
        lock (gate) { closed = true; }
        if (pool != null) pool.FrameArrived -= Frame;
        if (loop != null) { loop.DataAvailable -= Samples; loop.StopRecording(); loop.Dispose(); }
        session?.Dispose(); pool?.Dispose(); video?.Dispose(); audio?.Dispose(); device?.Dispose();
        if (native != 0) { Marshal.Release(native); native = 0; }
    }
}
