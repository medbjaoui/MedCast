package fr.medcast;
import java.io.*;
import java.util.*;
public class Test{
 public static void main(String[] args)throws Exception{
  ByteArrayOutputStream out=new ByteArrayOutputStream();
  Wire.send(new DataOutputStream(out),1,42,new byte[]{8,9});
  assert Arrays.equals(out.toByteArray(),new byte[]{1,0,0,0,0,0,0,0,42,0,0,0,2,8,9});
  Wire w=new Wire();w.read(new DataInputStream(new ByteArrayInputStream(out.toByteArray())));
  assert w.type==1&&w.pts==42&&w.size==2;
  assert Pair.proof("0123","test").equals("3E9051218CE4494330FEBB80101520D927F628DF1DE79994A60131843BD3DFB9");
  assert !Pair.proof("0124","test").equals(Pair.proof("0123","test"));
  for(int i=0;i<1000;i++)assert Pair.pin().matches("[0-9]{4}");
  System.out.println("Java Wire + PIN OK");
 }
}
