using System.Net.Sockets;
using System.Net;
using System.Diagnostics;
using System.Text;
static void Assert(bool ok){if(!ok)throw new Exception("Échec du test");}
using var stream=new MemoryStream();
Wire.Send(stream,1,42,[8,9]);
Assert(stream.ToArray().SequenceEqual(new byte[]{1,0,0,0,0,0,0,0,42,0,0,0,2,8,9}));
Assert(Wire.Proof("0123","test")=="3E9051218CE4494330FEBB80101520D927F628DF1DE79994A60131843BD3DFB9");
try{Pair.Local("8.8.8.8");throw new Exception();}catch(InvalidDataException){}
var home=Directory.CreateTempSubdirectory();
try{
 using var server=new Process{StartInfo=new ProcessStartInfo("java","-cp build fr.medcast.Peer"){RedirectStandardOutput=true,UseShellExecute=false}};
 server.Start();
 var port=int.Parse(server.StandardOutput.ReadLine()!);
 for(int i=0;i<2;i++){
  using var client=new TcpClient{ReceiveTimeout=5000};
  client.Connect(IPAddress.Loopback,port);
  using var s=client.GetStream();
  Pair.Open(s,home.FullName,()=>i==0?"0123":throw new Exception("PIN redemandé"));
  Wire.Text(s,"720");
  Wire.Send(s,1,42,[8,9]);
  Assert(Wire.Read(s,out long pts)=="OK"&&pts==42);
 }
 Assert(server.WaitForExit(5000)&&server.ExitCode==0);
 Console.WriteLine("Protocole C# ↔ Java, PIN et reconnexion OK");
}finally{home.Delete(true);}
