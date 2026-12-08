param([string]$Root = (Split-Path -Parent $PSScriptRoot))
Add-Type -AssemblyName System.Drawing
$code = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public class HoleScan {
    public static List<string> Scan(string path, int minArea) {
        var res = new List<string>();
        using (var bmp = new Bitmap(path)) {
            int w = bmp.Width, h = bmp.Height;
            var data = bmp.LockBits(new Rectangle(0,0,w,h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            int stride = data.Stride;
            byte[] buf = new byte[stride*h];
            Marshal.Copy(data.Scan0, buf, 0, buf.Length);
            bmp.UnlockBits(data);
            Func<int,int,long> idx = (x,y) => (long)y*stride + x*4;
            bool[] light = new bool[w*h];
            for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
                long i = idx(x,y);
                byte b=buf[i], g=buf[i+1], r=buf[i+2], a=buf[i+3];
                int max = Math.Max(r, Math.Max(g,b)), min = Math.Min(r, Math.Min(g,b));
                light[y*w+x] = (a > 200 && min > 224 && (max-min) < 24);
            }
            bool[] seen = new bool[w*h];
            int[] stack = new int[w*h];
            for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
                int p0 = y*w+x;
                if (!light[p0] || seen[p0]) continue;
                int sp = 0; stack[sp++] = p0; seen[p0] = true;
                int minX=x, maxX=x, minY=y, maxY=y, cnt=0;
                bool border = false, touchAlpha = false;
                long sR=0,sG=0,sB=0;
                while (sp > 0) {
                    int p = stack[--sp];
                    int px = p % w, py = p / w;
                    cnt++;
                    if (px==0||py==0||px==w-1||py==h-1) border = true;
                    if (px<minX) minX=px; if (px>maxX) maxX=px;
                    if (py<minY) minY=py; if (py>maxY) maxY=py;
                    long i = idx(px,py);
                    sR += buf[i+2]; sG += buf[i+1]; sB += buf[i];
                    // 邻居
                    for (int d=0; d<4; d++) {
                        int nx = px + (d==0?1:(d==1?-1:0));
                        int ny = py + (d==2?1:(d==3?-1:0));
                        if (nx<0||ny<0||nx>=w||ny>=h) continue;
                        int np = ny*w+nx;
                        byte na = buf[idx(nx,ny)+3];
                        if (na < 120) touchAlpha = true;
                        if (light[np] && !seen[np]) { seen[np]=true; stack[sp++]=np; }
                    }
                }
                if (cnt >= minArea && !border) {
                    double mR = (double)sR/cnt, mG=(double)sG/cnt, mB=(double)sB/cnt;
                    res.Add(string.Format("area={0,6} box=({1},{2})-({3},{4}) {5}x{6} mean=({7:F0},{8:F0},{9:F0}) alphaEdge={10}",
                        cnt, minX, minY, maxX, maxY, maxX-minX+1, maxY-minY+1, mR, mG, mB, touchAlpha));
                }
            }
        }
        return res;
    }
}
'@
$refs = @([System.Drawing.Bitmap].Assembly.Location, [System.Collections.Generic.List[string]].Assembly.Location)
Add-Type -TypeDefinition $code -ReferencedAssemblies $refs

$files = Get-ChildItem -LiteralPath (Join-Path $Root 'assets\day') -Filter *.png
$files += Get-ChildItem -LiteralPath (Join-Path $Root 'assets\night') -Filter *.png
foreach ($f in $files) {
    "=== $($f.Directory.Name)\$($f.Name)"
    [HoleScan]::Scan($f.FullName, 120) | Sort-Object { [int]($_ -split 'area=\s*')[1].Split(' ')[0] } -Descending | Select-Object -First 14 | ForEach-Object { "  $_" }
}
