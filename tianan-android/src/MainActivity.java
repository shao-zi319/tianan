package com.tianan.questions;

import android.app.Activity;
import android.content.res.Configuration;
import android.os.Bundle;
import android.view.View;
import android.widget.FrameLayout;
import android.content.Intent;
import android.net.Uri;
import android.webkit.*;
import android.security.keystore.*;
import android.util.Base64;
import android.util.AtomicFile;
import java.io.*;
import java.net.URL;
import java.security.*;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.HttpsURLConnection;
import org.json.JSONObject;
import static java.nio.charset.StandardCharsets.UTF_8;

public class MainActivity extends Activity {
    private WebView web;
    private static final class ReviewCall {
        volatile HttpsURLConnection connection;
        volatile boolean cancelled;
    }
    private final ConcurrentMap<Integer,ReviewCall> reviews=new ConcurrentHashMap<>();
    private ValueCallback<Uri[]> picker;
    private final ExecutorService pool=Executors.newFixedThreadPool(4);
    private static final String ROOT="https://appassets.androidplatform.net/";

    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        web=new WebView(this);
        FrameLayout container=new FrameLayout(this);
        container.addView(web);
        setContentView(container);
        container.setOnApplyWindowInsetsListener((v,i)->{
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),
                i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());
            return i.consumeSystemWindowInsets();
        });
        WebSettings s=web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setDomStorageEnabled(true);
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest r){return true;}
            @Override public WebResourceResponse shouldInterceptRequest(WebView w,WebResourceRequest r){
                String url=r.getUrl().toString();
                if(url.startsWith(ROOT)){
                    String name=url.substring(ROOT.length());
                    if(name.matches("[a-zA-Z0-9_-]+\\.(js|css|html|svg)"))try{
                        String mime=name.endsWith(".js")?"application/javascript":name.endsWith(".svg")?
                            "image/svg+xml":name.endsWith(".css")?"text/css":"text/html";
                        return new WebResourceResponse(mime,"UTF-8",getAssets().open(name));
                    }catch(IOException ignored){}
                }
                return new WebResourceResponse("text/plain","UTF-8",null);
            }
        });
        web.setWebChromeClient(new WebChromeClient(){
            @Override public boolean onShowFileChooser(WebView view,ValueCallback<Uri[]> callback,FileChooserParams p){
                if(picker!=null)picker.onReceiveValue(null);
                picker=callback;
                boolean images=false;
                for(String type:p.getAcceptTypes())if(type.startsWith("image/"))images=true;
                try{ startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType(images?"image/*":"*/*")
                    .putExtra(Intent.EXTRA_ALLOW_MULTIPLE,images && p.getMode()==FileChooserParams.MODE_OPEN_MULTIPLE),5); }
                catch(Exception e){ picker.onReceiveValue(null);picker=null; }
                return true;
            }
        });
        web.addJavascriptInterface(new Bridge(),"Native");
        web.loadUrl(ROOT+"index.html");
    }

    @Override protected void onActivityResult(int request,int status,Intent data){
        super.onActivityResult(request,status,data);
        if(request==5 && picker!=null){
            Uri u=status==RESULT_OK && data!=null?data.getData():null;
            java.util.ArrayList<Uri> selected=new java.util.ArrayList<>();
            if(status==RESULT_OK && data!=null && data.getClipData()!=null){
                for(int i=0;i<Math.min(7,data.getClipData().getItemCount());i++){
                    Uri uri=data.getClipData().getItemAt(i).getUri();
                    if(uri!=null && "content".equals(uri.getScheme()))selected.add(uri);
                }
            }else if(u!=null && "content".equals(u.getScheme()))selected.add(u);
            picker.onReceiveValue(selected.isEmpty()?null:selected.toArray(new Uri[0]));
            picker=null;
        }
    }
    @Override public void onConfigurationChanged(Configuration next){
        super.onConfigurationChanged(next);
        web.evaluateJavascript("typeof appearance==='function' && appearance()",null);
    }
    @Override public void onBackPressed(){
        web.evaluateJavascript("typeof back==='function' && back()",v->{
            if(!"true".equals(v))moveTaskToBack(true);
        });
    }
    @Override protected void onDestroy(){
        pool.shutdownNow();
        web.destroy();
        super.onDestroy();
    }

    private SecretKey secret() throws Exception {
        KeyStore store=KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        String alias="tianan-v1";
        if(store.containsAlias(alias))return (SecretKey)store.getKey(alias,null);
        KeyGenerator g=KeyGenerator.getInstance("AES","AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build());
        return g.generateKey();
    }
    public class Bridge {
        @JavascriptInterface public void setAppearance(boolean dark){
            runOnUiThread(()->{
                if(isDestroyed())return;
                int color=dark?0xff101516:0xfff9fbfa;
                View decor=getWindow().getDecorView();
                int flags=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                int old=decor.getSystemUiVisibility();
                decor.setSystemUiVisibility(dark?old&~flags:old|flags);
                getWindow().setStatusBarColor(color);
                getWindow().setNavigationBarColor(color);
                decor.setBackgroundColor(color);
                web.setBackgroundColor(color);
            });
        }
        @JavascriptInterface public boolean systemDark(){
            return (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        }
        @JavascriptInterface public void cancelAI(int id){
            ReviewCall call=reviews.get(id);
            if(call==null)return;
            call.cancelled=true;
            HttpsURLConnection c=call.connection;
            if(c!=null)pool.execute(c::disconnect);
        }
        @JavascriptInterface public String hash(String input){
            try{
                StringBuilder out=new StringBuilder();
                for(byte b:MessageDigest.getInstance("SHA-256").digest(input.getBytes(UTF_8)))
                    out.append(String.format("%02x",b&255));
                return out.toString();
            }catch(Exception e){throw new IllegalStateException(e);}
        }
        @JavascriptInterface public String read(String key){
            try{
                String value=getSharedPreferences("vault",0).getString(key,"");
                if(value.isEmpty())return "";
                byte[] bytes=Base64.decode(value,Base64.NO_WRAP);
                Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
                c.init(Cipher.DECRYPT_MODE,secret(),new GCMParameterSpec(128,bytes,0,12));
                c.updateAAD((Target.API+key).getBytes(UTF_8));
                return new String(c.doFinal(bytes,12,bytes.length-12),UTF_8);
            }catch(Exception e){return null;}
        }
        @JavascriptInterface public boolean save(String key,String value){
            try{
                android.content.SharedPreferences.Editor edit=getSharedPreferences("vault",0).edit();
                if(value.isEmpty())return edit.remove(key).commit();
                Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
                c.init(Cipher.ENCRYPT_MODE,secret());
                c.updateAAD((Target.API+key).getBytes(UTF_8));
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                out.write(c.getIV());out.write(c.doFinal(value.getBytes(UTF_8)));
                return edit.putString(key,Base64.encodeToString(out.toByteArray(),Base64.NO_WRAP)).commit();
            }catch(Exception e){return false;}
        }
        // Keep large papers and account-specific study logs out of the WebView storage quota.
        private AtomicFile studyFile(String name){
            return new AtomicFile(new File(getFilesDir(),"study-"+hash(name)));
        }
        @JavascriptInterface public synchronized String loadStudy(String name){
            try{return new String(studyFile(name).readFully(),UTF_8);}
            catch(IOException e){return "";}
        }
        @JavascriptInterface public synchronized void deleteImage(String digest){
            if(digest!=null && digest.matches("[0-9a-f]{64}"))studyFile("image_"+digest).delete();
        }
        @JavascriptInterface public synchronized boolean saveStudy(String name,String value){
            AtomicFile file=studyFile(name);
            FileOutputStream stream=null;
            try{
                stream=file.startWrite();
                stream.write(value.getBytes(UTF_8));
                file.finishWrite(stream);
                return true;
            }catch(IOException e){file.failWrite(stream);return false;}
        }
        private byte[] multipart(String body,String boundary)throws Exception{
            JSONObject fields=new JSONObject(body);
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            String prefix="--"+boundary+"\r\nContent-Disposition: form-data; name=\"";
            for(String key:new String[]{"parent","code"}){
                String value=fields.getString(key);
                if(!value.matches("[CP0-9-]{0,32}"))throw new IOException();
                out.write((prefix+key+"\"\r\n\r\n"+value+"\r\n").getBytes(UTF_8));
            }
            out.write((prefix+"file\"; filename=\"image\"\r\nContent-Type: application/octet-stream\r\n\r\n").getBytes(UTF_8));
            out.write(Base64.decode(fields.getString("content"),Base64.DEFAULT));
            out.write(("\r\n--"+boundary+"--\r\n").getBytes(UTF_8));
            return out.toByteArray();
        }
        @JavascriptInterface public void request(int id,String path,String token,String body,boolean ai){
            ReviewCall review=ai?new ReviewCall():null;
            if(ai)reviews.put(id,review);
            pool.execute(()->{
                HttpsURLConnection c=null;
                try{
                    boolean upload=!ai && "admin/image/upload".equals(path);
                    boolean binary=!ai && ("banks/image".equals(path)||"admin/image/read".equals(path));
                    if(!ai && !upload && !binary && !path.matches("[a-z]+(/[a-z]+)?") && !"admin/user/delete".equals(path))throw new IOException();
                    if (!ai && Target.API.isEmpty()) {reply(id,-2,"");return;}
                    URL url=new URL(ai?path:Target.API+path);
                    if(!"https".equals(url.getProtocol())||url.getUserInfo()!=null)throw new IOException();
                    c=(HttpsURLConnection)url.openConnection();
                    if(ai){
                        review.connection=c;
                        if(review.cancelled)return;
                    }
                    c.setConnectTimeout(8000);c.setReadTimeout(ai?60000:15000);
                    c.setInstanceFollowRedirects(false);c.setUseCaches(false);
                    c.setRequestMethod("POST");c.setDoOutput(true);
                    String boundary="TiananBoundary"+System.nanoTime();
                    if(!ai)c.setRequestProperty("X-Tianan-Images","1");
                    c.setRequestProperty("Content-Type",upload?"multipart/form-data; boundary="+boundary:"application/json");
                    c.setRequestProperty("Accept",binary?"image/*, application/json":"application/json");
                    if(!token.isEmpty())c.setRequestProperty("Authorization","Bearer "+token);
                    try(OutputStream out=c.getOutputStream()){out.write(upload?multipart(body,boundary):body.getBytes(UTF_8));}
                    int status=c.getResponseCode();
                    ByteArrayOutputStream data=new ByteArrayOutputStream();
                    try(InputStream in=status>=400?c.getErrorStream():c.getInputStream()){
                        byte[] buf=new byte[8192];int n;
                        while(in!=null && (n=in.read(buf))!=-1){
                            if(data.size()+n>(ai?262144:8388608))throw new IOException();
                            data.write(buf,0,n);
                        }
                    }
                    if(binary && status==200){
                        JSONObject payload=new JSONObject().put("bytes",Base64.encodeToString(data.toByteArray(),Base64.NO_WRAP));
                        reply(id,status,new JSONObject().put("code",0).put("message","ok").put("data",payload).toString());
                    }else reply(id,status,data.toString("UTF-8"));
                }catch(Exception e){reply(id,e instanceof javax.net.ssl.SSLException?-1:0,"");}
                finally{
                    if(ai)reviews.remove(id,review);
                    if(c!=null)c.disconnect();
                }
            });
        }
        private void reply(int id,int status,String body){
            String js="receive("+id+","+status+","+JSONObject.quote(body)+")";
            runOnUiThread(()->{if(!isDestroyed())web.evaluateJavascript(js,null);});
        }
    }
}
