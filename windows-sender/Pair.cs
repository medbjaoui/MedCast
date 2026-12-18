using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Net;

static class Pair
{
    public static IPAddress Local(string input)
    {
        if (IPAddress.TryParse(input, out var ip) &&
           ip.GetAddressBytes() is [10, _, _, _] or [172, >= 16 and <= 31, _, _] or [192, 168, _, _] or [127, _, _, _]) return ip;
        throw new InvalidDataException("Indiquez une adresse IPv4 privée.");
    }
    public static void Open(Stream s, string directory, Func<string> ask)
    {
        Directory.CreateDirectory(directory);
        var path = Path.Combine(directory, "id");
        if (!File.Exists(path)) File.WriteAllText(path, Guid.NewGuid().ToString().ToUpperInvariant());
        var id = File.ReadAllText(path);
        using var key = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
        var pub = key.ExportParameters(false).Q;
        byte[] point = [4, .. pub.X!, .. pub.Y!];
        Wire.Text(s, "MC1 " + id + " " + Convert.ToBase64String(point));
        var fields = Wire.Read(s, out _).Split(' ');
        if (fields.Length != 3 || fields[0] is not ("PIN" or "KNOWN") || !Guid.TryParseExact(fields[1], "D", out var tv)) throw new InvalidDataException();
        var remote = Convert.FromBase64String(fields[2]);
        if (remote.Length != 65 || remote[0] != 4) throw new InvalidDataException();
        using var peer = ECDiffieHellman.Create(new ECParameters { Curve = ECCurve.NamedCurves.nistP256, Q = new ECPoint { X = remote[1..33], Y = remote[33..] } });
        string context = Convert.ToBase64String(key.DeriveRawSecretAgreement(peer.PublicKey)) + id + fields[1];
        var store = Path.Combine(directory, tv.ToString() + ".key");
        bool first = fields[0] == "PIN";
        var secret = first ? ask() : File.ReadAllText(store);
        if (first && (secret.Length != 4 || !int.TryParse(secret, out _))) throw new InvalidDataException("PIN invalide");
        Wire.Text(s, Wire.Proof(secret, "Mac" + context));
        if (!CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(Wire.Read(s, out _)), Encoding.UTF8.GetBytes(Wire.Proof(secret, "TV" + context))))
            throw new InvalidDataException("Jumelage refusé");
        if (first) File.WriteAllText(store, Wire.Proof(secret, "Trust" + context));
    }
}
