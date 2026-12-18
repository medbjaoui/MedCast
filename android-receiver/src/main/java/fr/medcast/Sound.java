package fr.medcast;
import android.media.*;
import java.nio.ByteBuffer;

final class Sound implements AutoCloseable {
 MediaCodec codec;
 AudioTrack track;
 final MediaCodec.BufferInfo info=new MediaCodec.BufferInfo();
 long written;
 Sound()throws Exception{
  try{
   MediaFormat f=MediaFormat.createAudioFormat("audio/mp4a-latm",48000,2);
   f.setByteBuffer("csd-0",ByteBuffer.wrap(new byte[]{0x11,(byte)0x90}));
   codec=MediaCodec.createDecoderByType("audio/mp4a-latm");
   codec.configure(f,null,null,0);codec.start();
   track=new AudioTrack.Builder().setAudioFormat(new AudioFormat.Builder()
    .setEncoding(2).setSampleRate(48000).setChannelMask(12).build())
    .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
    .setBufferSizeInBytes(Math.max(12288,AudioTrack.getMinBufferSize(48000,12,2))).build();
   track.play();
  }catch(Exception e){close();throw e;}
 }
 void push(byte[] data,int n,long pts,long clock){
  int i=codec.dequeueInputBuffer(2000);
  if(i>=0){
   codec.getInputBuffer(i).put(data,0,n);codec.queueInputBuffer(i,0,n,pts,0);
  }
  while(true){
   i=codec.dequeueOutputBuffer(info,0);
   if(i==-1)return;
   if(i<0)continue;
   long ahead=(written-Integer.toUnsignedLong(track.getPlaybackHeadPosition()))*1000000000L/48000;
   long delta=clock+info.presentationTimeUs*1000-System.nanoTime()-ahead;
   if(delta>15000000 && delta<100000000){
    int frames=(int)(delta*48000/1000000000L);
    written+=Math.max(0,track.write(silence,0,Math.min(frames*4,silence.length),1))/4;
   }
   if(delta>=-45000000 && delta<100000000)
    written+=Math.max(0,track.write(codec.getOutputBuffer(i),info.size,1))/4;
   codec.releaseOutputBuffer(i,false);
  }
 }
 final byte[] silence=new byte[12288];
 public void close(){if(track!=null)track.release();if(codec!=null)codec.release();}
}
