using System;
using System.Buffers.Binary;
using System.IO;
using System.Text;
using System.Security.Cryptography;

static class Wire
{
    public const int Max = 524288;
    public static void Send(Stream s, byte kind, long pts, ReadOnlySpan<byte> data)
    {
        if (data.Length > Max || pts < 0) throw new InvalidDataException();
        Span<byte> h = stackalloc byte[13]; h[0] = kind;
        BinaryPrimitives.WriteInt64BigEndian(h[1..], pts);
        BinaryPrimitives.WriteInt32BigEndian(h[9..], data.Length);
        lock (s) { s.Write(h); s.Write(data); }
    }
    public static void Text(Stream s, string msg, long pts = 0) => Send(s, 0, pts, Encoding.UTF8.GetBytes(msg));
    public static string Read(Stream s, out long pts)
    {
        Span<byte> h = stackalloc byte[13]; s.ReadExactly(h);
        pts = BinaryPrimitives.ReadInt64BigEndian(h[1..]);
        int n = BinaryPrimitives.ReadInt32BigEndian(h[9..]);
        if (h[0] != 0 || n < 0 || n > 4096 || pts < 0) throw new InvalidDataException();
        byte[] b = new byte[n]; s.ReadExactly(b); return Encoding.UTF8.GetString(b);
    }
    public static string Proof(string secret, string nonce) => Convert.ToHexString(
    HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), Encoding.UTF8.GetBytes(nonce)));
}
