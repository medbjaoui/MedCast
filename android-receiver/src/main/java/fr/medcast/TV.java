package fr.medcast;

import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.net.*;
import java.security.MessageDigest;
import java.util.*;
import android.net.wifi.WifiManager;
import static java.nio.charset.StandardCharsets.UTF_8;

public final class TV extends Activity implements SurfaceHolder.Callback {
 TextView title,stats;
 volatile Host host;
 SharedPreferences prefs;
 boolean visible;
 String name;
 public void onCreate(Bundle b){
  super.onCreate(b);
  prefs=getSharedPreferences("trust",0);
  name=Build.MODEL;
  getWindow().getDecorView().setSystemUiVisibility(5894);
  FrameLayout root=new FrameLayout(this);
  SurfaceView screen=new SurfaceView(this);
  root.addView(screen);screen.getHolder().addCallback(this);
  title=new TextView(this);title.setGravity(Gravity.CENTER);title.setTextSize(26);
  title.setTextColor(Color.WHITE);title.setBackgroundColor(0xff102035);
  root.addView(title);
  stats=new TextView(this);stats.setTextColor(0xff56e2c2);stats.setTextSize(16);
  stats.setPadding(20,12,20,12);stats.setBackgroundColor(0xb0000000);
  root.addView(stats,new FrameLayout.LayoutParams(-2,-2));
  stats.setVisibility(View.GONE);setContentView(root);
 }
 public boolean onKeyDown(int code,KeyEvent e){
  if(code==KeyEvent.KEYCODE_BACK){finish();return true;}
  if(code==KeyEvent.KEYCODE_DPAD_CENTER || code==KeyEvent.KEYCODE_ENTER){
   if(e.getRepeatCount()==0){
    visible=!visible;stats.setVisibility(visible?View.VISIBLE:View.GONE);
   }
   return true;
  }
  if(code==KeyEvent.KEYCODE_MENU && title.getVisibility()==View.VISIBLE){
   prefs.edit().clear().apply();Toast.makeText(this,"Jumelages effacés",0).show();return true;
  }
  return super.onKeyDown(code,e);
 }
 public void surfaceCreated(SurfaceHolder h){
  host=new Host(h.getSurface());host.start();
 }
 public void surfaceChanged(SurfaceHolder h,int f,int w,int height){}
 public void surfaceDestroyed(SurfaceHolder h){
  Host old=host;host=null;if(old!=null)old.quit();
  getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
 }
 static boolean local(InetAddress a){return a instanceof Inet4Address && (a.isSiteLocalAddress()||a.isLoopbackAddress());}
 static String ips(){
  StringBuilder s=new StringBuilder();
  try{for(NetworkInterface n:Collections.list(NetworkInterface.getNetworkInterfaces()))
   for(InetAddress a:Collections.list(n.getInetAddresses()))
    if(local(a)&&!a.isLoopbackAddress())s.append("  ").append(a.getHostAddress());
  }catch(Exception ignored){}
  return s.toString();
 }
 static void release(AutoCloseable c){try{if(c!=null)c.close();}catch(Exception ignored){}}
 final class Host extends Thread{
  final Surface surface;
  volatile ServerSocket listener;volatile DatagramSocket udp;volatile Socket client;
  volatile boolean done;
  String idle;
  Host(Surface s){surface=s;}
  void quit(){done=true;release(client);release(listener);release(udp);interrupt();}
  void show(String text){
   runOnUiThread(()->{
    if(host!=this)return;
    title.setText(text);title.setVisibility(text.isEmpty()?View.GONE:View.VISIBLE);
    if(text.isEmpty())getWindow().addFlags(128);
    else{getWindow().clearFlags(128);stats.setText("OK  ·  Statistiques     Menu  ·  Oublier les appareils");}
   });
  }
  void discover(){
   try(DatagramSocket d=new DatagramSocket(47770)){
    udp=d;byte[] buf=new byte[64],answer=("MEDCAST1 "+name).getBytes(UTF_8);
    while(!done){
     DatagramPacket p=new DatagramPacket(buf,buf.length);d.receive(p);
     if(local(p.getAddress()) && new String(buf,0,p.getLength(),UTF_8).equals("MEDCAST1"))
      d.send(new DatagramPacket(answer,answer.length,p.getSocketAddress()));
    }
   }catch(Exception ignored){}
  }
  public void run(){
   idle="MED CAST\n\nEn attente du PC ou Mac…\n"+name+ips()+"\n\nOK   Statistiques     •     Retour   Quitter";
   new Thread(this::discover).start();
   while(!done){
    try(ServerSocket server=new ServerSocket()){
     listener=server;server.setReuseAddress(true);server.bind(new InetSocketAddress(47771));
     while(!done){
      show(idle);
      try(Socket s=server.accept()){
       client=s;if(done||!local(s.getInetAddress()))continue;
       s.setTcpNoDelay(true);s.setSoTimeout(5000);
       session(s);
      }catch(Exception e){
       if(!done){android.util.Log.w("MedCast","Session",e);show(idle);SystemClock.sleep(250);}
      }finally{client=null;}
     }
    }catch(Exception e){if(!done){show("Port occupé");SystemClock.sleep(1000);}}
   }
  }
  final Wire w=new Wire();
  final byte[] data=new byte[Wire.MAX];
  String command(DataInputStream in)throws Exception{
   w.read(in);if(w.type!=0||w.size>1024)throw new IOException();
   in.readFully(data,0,w.size);return new String(data,0,w.size,UTF_8);
  }
  void session(Socket s)throws Exception{
   DataInputStream in=new DataInputStream(new BufferedInputStream(s.getInputStream(),16384));
   DataOutputStream out=new DataOutputStream(s.getOutputStream());
   String[] hello=command(in).split(" ");
   if(hello.length!=3||!hello[0].equals("MC1"))return;
   String id=UUID.fromString(hello[1]).toString().toUpperCase(Locale.ROOT);
   String tv=prefs.getString("tv",UUID.randomUUID().toString());
   prefs.edit().putString("tv",tv).apply();
   Pair p=new Pair(hello[2],id,tv);
   String key=prefs.getString(id,null);
   boolean first=key==null;
   if(first){key=Pair.pin();show("MED CAST\n\nCode à saisir sur le PC ou Mac\n\n"+key);s.setSoTimeout(60000);}
   Wire.send(out,0,0,((first?"PIN ":"KNOWN ")+tv+" "+p.pub).getBytes(UTF_8));
   if(!MessageDigest.isEqual(command(in).getBytes(UTF_8),Pair.proof(key,"Mac"+p.context).getBytes(UTF_8)))return;
   if(first)prefs.edit().putString(id,Pair.proof(key,"Trust"+p.context)).apply();
   Wire.send(out,0,0,Pair.proof(key,"TV"+p.context).getBytes(UTF_8));
   s.setSoTimeout(8000);
   WifiManager.WifiLock wifi=null;
   if(Build.VERSION.SDK_INT>=29){
    try{
     WifiManager manager=getApplicationContext().getSystemService(WifiManager.class);
     wifi=manager.createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY,"MedCast");
     wifi.acquire();
    }catch(RuntimeException ignored){}
   }
   Video v=null;Sound sound=null;
   long start=System.nanoTime(),clock=0,bytes=0,late=0;
   try{
    while(!done){
     // Drain the last decoded picture even if the desktop has stopped changing.
     if(v!=null && v.pending>0 && in.available()==0){
      for(int attempt=0;attempt<8 && v.pending>0 && in.available()==0;attempt++)v.drain(5000);
     }
     w.read(in);in.readFully(data,0,w.size);
     if(w.type==0){
      if(w.size>128)throw new IOException();
      String cmd=new String(data,0,w.size,UTF_8);
      if(cmd.equals("END"))return;
      if(cmd.equals("720")||cmd.equals("540")){
       release(v);v=null;release(sound);sound=null;
       int h=Integer.parseInt(cmd);
       v=new Video(surface,h*16/9,h);clock=0;show("");continue;
      }
      if(cmd.startsWith("PING ")&&v!=null){
       v.drain(0);
       double dt=Math.max(0.01,(System.nanoTime()-start)/1e9);
       String line=String.format(Locale.ROOT,"%.1f i/s   %.2f Mbit/s   RTT %s ms   %d perdues   retard %d ms",v.frames/dt,bytes*8e-6/dt,cmd.substring(5),v.drops,late);
       runOnUiThread(()->{if(host==this)stats.setText(line);});
       Wire.send(out,0,w.pts,(v.frames+" "+bytes+" "+v.drops+" "+late).getBytes(UTF_8));
       v.frames=v.drops=0;bytes=late=0;start=System.nanoTime();continue;
      }
      throw new IOException();
     }
     if(v==null||w.size==0||w.pts>Long.MAX_VALUE/1000)throw new IOException();
     long now=System.nanoTime();
     if(clock==0)clock=now+40000000L-w.pts*1000;
     long delta=(now-clock-w.pts*1000)/1000000;
     late=Math.max(late,delta);
     if(Math.abs(delta)>500)clock=now+40000000L-w.pts*1000;
     v.clock=clock;bytes+=w.size;
     if(w.type==1)v.push(data,w.size,w.pts);
     else if(w.type==2&&w.size<=8192){
      v.drain(0);if(sound==null)sound=new Sound();
      sound.push(data,w.size,w.pts,clock);
     }else throw new IOException();
    }
   }finally{
    release(v);release(sound);
    if(wifi!=null && wifi.isHeld())wifi.release();
   }
  }
 }
}
