using System;
using System.Runtime.InteropServices;
using System.IO;

// IMFClockStateSink followed by IMFSampleGrabberSinkCallback, in SDK order.
[ComVisible(true), Guid("8C7B80BF-EE42-4b59-B1DF-55668E1BDCA8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IGrab
{
    void Start(long t, long offset); void Stop(long t); void Pause(long t);
    void Restart(long t); void Rate(long t, float rate); void Clock(nint clock);
    void Sample(ref Guid kind, int flags, long time, long duration, nint data, int size);
    void Shutdown();
}
[ComVisible(true), ClassInterface(ClassInterfaceType.None)]
public sealed class Grab(Stream output, byte type) : IGrab
{
    public void Start(long t, long offset) { }
    public void Stop(long t) { }
    public void Pause(long t) { }
    public void Restart(long t) { }
    public void Rate(long t, float rate) { }
    public void Clock(nint clock) { }
    public void Shutdown() { }
    public unsafe void Sample(ref Guid kind, int flags, long time, long duration, nint data, int size)
    {
        try { Wire.Send(output, type, Math.Max(0, time / 10), new ReadOnlySpan<byte>((void*)data, size)); }
        catch { output.Dispose(); }
    }
}
unsafe sealed class Encoder : IDisposable
{
    [DllImport("mfplat")] public static extern int MFStartup(int v = 0x20070, int flags = 0);
    [DllImport("mfplat")] static extern int MFCreateMediaType(out nint p);
    [DllImport("mfplat")] static extern int MFCreateAttributes(out nint p, int n);
    [DllImport("mfplat")] static extern int MFCreateDXGIDeviceManager(out int token, out nint p);
    [DllImport("mfplat")] static extern int MFCreateDXGISurfaceBuffer(in Guid id, nint tex, int index, int flip, out nint p);
    [DllImport("mfplat")] static extern int MFCreateMemoryBuffer(int n, out nint p);
    [DllImport("mfplat")] static extern int MFCreateSample(out nint p);
    [DllImport("mf")] static extern int MFCreateSampleGrabberSinkActivate(nint mt, nint callback, out nint p);
    [DllImport("mfreadwrite")] static extern int MFCreateSinkWriterFromMediaSink(nint sink, nint attrs, out nint p);
    public static void Check(int hr) => Marshal.ThrowExceptionForHR(hr);
    // x64 COM slots. All arguments here are integers or pointers.
    static int Call(nint p, int i, nint a = 0, nint b = 0, nint c = 0) =>
    ((delegate* unmanaged[Stdcall]<nint, nint, nint, nint, int>)(*(nint**)p)[i])(p, a, b, c);
    static void Set(nint p, string key, nint v, int method = 21)
    {
        Guid g = new(key); Check(Call(p, method, (nint)(&g), v));
    }
    static void Id(nint p, string key, string value)
    {
        Guid g = new(value); Set(p, key, (nint)(&g), 24);
    }
    static void Release(nint p) { if (p != 0) Marshal.Release(p); }
    nint writer, sink, activate;
    readonly bool audio;
    readonly int fps;
    public Encoder(Stream output, nint device, int w, int h, int fps, int bits, bool audio = false)
    {
        this.audio = audio; this.fps = fps;
        nint src = 0, dst = 0, attrs = 0, manager = 0, cb = 0, codec = 0;
        try
        {
            Check(MFCreateMediaType(out src)); Check(MFCreateMediaType(out dst));
            foreach (nint p in new[] { src, dst })
            {
                bool enc = p == dst;
                const string tail = "-0000-0010-8000-00aa00389b71";
                Id(p, "48eba18e-f8c9-4687-bf11-0a74c9f96a8f", (audio ? "73647561" : "73646976") + tail);
                Id(p, "f7e34c9a-42e8-4714-b74b-cb29d72c35e5", (audio ? (enc ? "00001610" : "00000001") : (enc ? "34363248" : "3231564e")) + tail);
                if (audio)
                {
                    Set(p, "37e48bf5-645e-4c5b-89de-ada9e29b696a", 2);
                    Set(p, "5faeeae7-0290-4c31-9e8a-c534f68d9dba", 48000);
                    Set(p, "f2deb57f-40fa-4764-aa33-ed4f2d1ff669", 16);
                    Set(p, "1aab75c8-cfef-451c-ab95-ac034b8e1731", enc ? 16000 : 192000);
                    if (!enc) Set(p, "322de230-9eeb-43bd-ab7a-ff412251541d", 4);
                }
                else
                {
                    Set(p, "1652c33d-d6b2-4012-b834-72030849a37d", (nint)(((long)w << 32) + h), 22);
                    Set(p, "c459a2e8-3d2c-4e44-b132-fee5156c7bb0", (nint)(((long)fps << 32) + 1), 22);
                    Set(p, "e2724bb8-e676-4806-b4b2-a8d6efb44ccd", 2);
                    if (enc) { Set(p, "20332624-fb0d-4d9e-bd0d-cbf6786c102e", bits); Set(p, "ad76a80b-2d5c-4e0b-b375-64e520137036", 66); }
                }
            }
            cb = Marshal.GetComInterfaceForObject(new Grab(output, (byte)(audio ? 2 : 1)), typeof(IGrab));
            Check(MFCreateSampleGrabberSinkActivate(dst, cb, out activate));
            Set(activate, "0efda2c0-2b69-4e2e-ab8d-46dcbff7d25d", 1);
            Guid iid = new("6ef2a660-47c0-4666-b13d-cbb717f2fa2c");
            nint s = 0; Check(Call(activate, 33, (nint)(&iid), (nint)(&s))); sink = s;
            Check(MFCreateAttributes(out attrs, 4));
            Set(attrs, "9C27891A-ED7A-40e1-88E8-B22727A024EE", 1);
            if (device != 0)
            {
                Check(MFCreateDXGIDeviceManager(out int token, out manager)); Check(Call(manager, 7, device, token));
                Set(attrs, "ec822da2-e1e9-4b29-a0d8-563c719f5269", manager, 27);
                Set(attrs, "a634a91c-822b-41b9-a494-4de4643612b0", 1);
            }
            Check(MFCreateSinkWriterFromMediaSink(sink, attrs, out writer));
            if (!audio)
            {
                Check(MFCreateAttributes(out codec, 2));
                Set(codec, "95f31b26-95a4-41aa-9303-246a7fc6eef1", fps);
                Set(codec, "8d390aac-dc5c-4200-b57f-814d04babab2", 0);
            }
            Check(Call(writer, 4, 0, src, codec)); Check(Call(writer, 5));
        }
        catch { Dispose(); throw; }
        finally { foreach (var p in new[] { src, dst, attrs, manager, cb, codec }) Release(p); }
    }
    public void Write(nint texture, ReadOnlySpan<byte> bytes, long ticks, int size)
    {
        nint buffer = 0, sample = 0;
        try
        {
            if (texture != 0) Check(MFCreateDXGISurfaceBuffer(new Guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c"), texture, 0, 0, out buffer));
            else
            {
                Check(MFCreateMemoryBuffer(size, out buffer)); nint ptr = 0;
                Check(Call(buffer, 3, (nint)(&ptr))); bytes.CopyTo(new Span<byte>((void*)ptr, size)); Check(Call(buffer, 4));
            }
            Check(Call(buffer, 6, size)); Check(MFCreateSample(out sample));
            Check(Call(sample, 36, (nint)ticks)); Check(Call(sample, 38, (nint)(audio ? size * 10000000L / 192000 : 10000000L / fps)));
            Check(Call(sample, 42, buffer)); Check(Call(writer, 6, 0, sample));
        }
        finally { Release(buffer); Release(sample); }
    }
    public void Dispose()
    {
        Release(writer); writer = 0;
        if (activate != 0) Call(activate, 34);
        Release(sink); Release(activate); sink = activate = 0;
    }
}
