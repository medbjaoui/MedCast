package fr.medcast;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.security.spec.*;
import javax.crypto.*;
import javax.crypto.spec.SecretKeySpec;
import java.util.*;

final class Pair {
 static final SecureRandom random=new SecureRandom();
 static String pin(){return String.format(Locale.ROOT,"%04d",random.nextInt(10000));}
 static String proof(String key,String msg)throws Exception{
  Mac m=Mac.getInstance("HmacSHA256");
  m.init(new SecretKeySpec(key.getBytes(StandardCharsets.UTF_8),"HmacSHA256"));
  StringBuilder b=new StringBuilder();
  for(byte v:m.doFinal(msg.getBytes(StandardCharsets.UTF_8)))b.append(String.format(Locale.ROOT,"%02X",v));
  return b.toString();
 }
 String pub,context;
 Pair(String encoded,String id,String tv)throws Exception{
  byte[] point=Base64.getDecoder().decode(encoded);
  if(point.length!=65||point[0]!=4)throw new GeneralSecurityException();
  KeyPairGenerator gen=KeyPairGenerator.getInstance("EC");
  gen.initialize(new ECGenParameterSpec("secp256r1"));
  KeyPair keys=gen.generateKeyPair();
  byte[] spki=keys.getPublic().getEncoded();
  pub=Base64.getEncoder().encodeToString(Arrays.copyOfRange(spki,spki.length-65,spki.length));
  System.arraycopy(point,0,spki,spki.length-65,65);
  KeyAgreement k=KeyAgreement.getInstance("ECDH");k.init(keys.getPrivate());
  k.doPhase(KeyFactory.getInstance("EC").generatePublic(new X509EncodedKeySpec(spki)),true);
  context=Base64.getEncoder().encodeToString(k.generateSecret())+id+tv;
 }
}
