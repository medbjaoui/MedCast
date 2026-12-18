package fr.medcast;
import java.io.*;
import java.net.*;
import java.util.UUID;
import static java.nio.charset.StandardCharsets.UTF_8;
public class Peer {
 static String read(DataInputStream in)throws Exception{
  Wire w=new Wire();w.read(in);if(w.type!=0)throw new IOException();
  byte[] bytes=new byte[w.size];in.readFully(bytes);return new String(bytes,UTF_8);
 }
 public static void main(String[] args)throws Exception{
  try(ServerSocket listener=new ServerSocket(0,1,InetAddress.getByName("127.0.0.1"))){
   listener.setSoTimeout(10000);System.out.println(listener.getLocalPort());
   String tv=UUID.randomUUID().toString(),key="0123";
   for(int i=0;i<2;i++)try(Socket s=listener.accept()){
    s.setSoTimeout(5000);
    DataInputStream in=new DataInputStream(s.getInputStream());
    DataOutputStream out=new DataOutputStream(s.getOutputStream());
    String[] a=read(in).split(" ");
    Pair p=new Pair(a[2],a[1],tv);
    Wire.send(out,0,0,((i==0?"PIN ":"KNOWN ")+tv+" "+p.pub).getBytes(UTF_8));
    if(!read(in).equals(Pair.proof(key,"Mac"+p.context)))throw new IOException();
    Wire.send(out,0,0,Pair.proof(key,"TV"+p.context).getBytes(UTF_8));
    key=Pair.proof(key,"Trust"+p.context);
    if(!read(in).equals("720"))throw new IOException();
    Wire w=new Wire();w.read(in);
    if(w.size!=2||w.type!=1||in.readShort()!=0x0809)throw new IOException();
    Wire.send(out,0,w.pts,"OK".getBytes(UTF_8));
   }
  }
 }
}
