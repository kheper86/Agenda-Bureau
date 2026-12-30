using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;

public static class AgendaVault {
    static readonly byte[] Magic = Encoding.ASCII.GetBytes("AGBVA001");
    const int Iterations = 250000;
    static byte[] RandomBytes(int size) {
        byte[] b=new byte[size]; using(var rng=RandomNumberGenerator.Create()) rng.GetBytes(b); return b;
    }
    static byte[] Join(params byte[][] parts) {
        using(var m=new MemoryStream()) { foreach(var p in parts) m.Write(p,0,p.Length); return m.ToArray(); }
    }
    static byte[] Slice(byte[] b,int offset,int size) {
        byte[] r=new byte[size]; Buffer.BlockCopy(b,offset,r,0,size); return r;
    }
    static byte[] Keys(string password,byte[] salt) {
        using(var k=new Rfc2898DeriveBytes(password,salt,Iterations,HashAlgorithmName.SHA256)) return k.GetBytes(64);
    }
    static byte[] Mac(byte[] data,byte[] key) {
        using(var h=new HMACSHA256(key)) return h.ComputeHash(data);
    }
    public static byte[] Protect(string value,string password) {
        byte[] salt=RandomBytes(16), iv=RandomBytes(16), keys=Keys(password,salt);
        try {
            byte[] encrypted;
            using(var aes=Aes.Create()) {
                aes.Key=Slice(keys,0,32); aes.IV=iv; aes.Mode=CipherMode.CBC; aes.Padding=PaddingMode.PKCS7;
                byte[] plain=Encoding.UTF8.GetBytes(value);
                using(var enc=aes.CreateEncryptor()) encrypted=enc.TransformFinalBlock(plain,0,plain.Length);
            }
            byte[] body=Join(Magic,salt,iv,encrypted);
            return Join(body,Mac(body,Slice(keys,32,32)));
        } finally { Array.Clear(keys,0,keys.Length); }
    }
    public static string Unprotect(byte[] data,string password) {
        if(data==null || data.Length<88) throw new CryptographicException("Fichier invalide.");
        for(int i=0;i<Magic.Length;i++) if(data[i]!=Magic[i]) throw new CryptographicException("Fichier invalide.");
        byte[] keys=Keys(password,Slice(data,8,16));
        try {
            byte[] body=Slice(data,0,data.Length-32), expected=Mac(body,Slice(keys,32,32));
            int diff=0; for(int i=0;i<32;i++) diff |= expected[i]^data[data.Length-32+i];
            if(diff!=0) throw new CryptographicException("Mot de passe incorrect ou fichier endommagé.");
            using(var aes=Aes.Create()) {
                aes.Key=Slice(keys,0,32); aes.IV=Slice(data,24,16); aes.Mode=CipherMode.CBC; aes.Padding=PaddingMode.PKCS7;
                using(var dec=aes.CreateDecryptor()) {
                    byte[] plain=dec.TransformFinalBlock(data,40,data.Length-72);
                    return Encoding.UTF8.GetString(plain);
                }
            }
        } finally { Array.Clear(keys,0,keys.Length); }
    }
}
