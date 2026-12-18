package fr.medcast;
import java.io.*;
final class Wire {
 static final int MAX=512*1024;
 int type,size; long pts;
 void read(DataInputStream in)throws IOException{
  type=in.readUnsignedByte();pts=in.readLong();size=in.readInt();
  if(size<0||size>MAX||pts<0)throw new IOException("Trame invalide");
 }
 static void send(DataOutputStream out,int type,long pts,byte[] b)throws IOException{
  out.writeByte(type);out.writeLong(pts);out.writeInt(b.length);out.write(b);out.flush();
 }
}
