package fr.medcast;
import android.media.*;
import android.view.Surface;
import java.io.*;
class Video implements AutoCloseable {
 MediaCodec codec;
 final MediaCodec.BufferInfo info=new MediaCodec.BufferInfo();
 int frames,drops,pending;
 long clock;
 Video(Surface s,int w,int h)throws Exception{
  MediaFormat f=MediaFormat.createVideoFormat("video/avc",w,h);
  f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE,Wire.MAX);
  for(MediaCodecInfo c:new MediaCodecList(0).getCodecInfos()){
   if(c.isEncoder()||c.getName().matches("(?i).*(google|c2.android|ffmpeg).*"))continue;
   if(android.os.Build.VERSION.SDK_INT>=29&&!c.isHardwareAccelerated())continue;
   for(String t:c.getSupportedTypes())if(t.equals("video/avc")){
    try{
     codec=MediaCodec.createByCodecName(c.getName());
     if(c.getCapabilitiesForType(t).isFeatureSupported("low-latency"))f.setInteger("low-latency",1);
     codec.configure(f,s,null,0);codec.start();return;
    }catch(Exception e){close();}
   }
  }
  throw new IOException("Décodeur matériel indisponible");
 }
 void drain(long timeout){
  while(true){
   int i=codec.dequeueOutputBuffer(info,timeout);
   if(i==-1)return;
   if(i<0)continue;
   pending=Math.max(0,pending-1);
   long when=clock+info.presentationTimeUs*1000;
   if(when<System.nanoTime()-90000000L){codec.releaseOutputBuffer(i,false);drops++;}
   else{codec.releaseOutputBuffer(i,when);frames++;}
   timeout=0;
  }
 }
 void push(byte[] b,int n,long pts)throws IOException{
  drain(pending>=3?180000:0);
  if(pending>=3)throw new IOException("Décodeur bloqué");
  int i=codec.dequeueInputBuffer(120000);
  if(i<0)throw new IOException("Tampon indisponible");
  codec.getInputBuffer(i).put(b,0,n);
  codec.queueInputBuffer(i,0,n,pts,0);pending++;drain(0);
 }
 public void close(){if(codec!=null)codec.release();codec=null;}
}
