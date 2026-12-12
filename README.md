# ZBox

**ZBox**, BusyBox / Toybox benzeri, çok-çağrılı (multicall) bir Linux
kullanıcı-uzayı (userspace) araç kutusudur. **Zig** dili ile yazılmıştır:

- Uygulama (applet) çekirdeği ve iş mantığı **Zig** ile,
- bir C API katmanı (`csrc/`, `include/zbox.h`) ile libc'ye ince bir köprü,
- tamamen C ile yazılmış küçük applet'ler (`csrc/applets_c.c`),
- Zig'in gömülü clang'i ile C kaynakları derlenerek,

...tek bir `zbox` ikili dosyası (binary) içinde birleştirilir.

> Durum: **v0.1.2**.

## Derleme

Gerekenler: **Zig 0.17.x** (C derleyici gerekmez; Zig kendi clang'ini
kullanır). Bu depoda Zig `/usr/local/zig/zig` olarak bulunur; aşağıdaki
komutlarda `zig` yerine `/usr/local/zig/zig` yazın (veya PATH'e ekleyin /
`make` kullanın).

```sh
zig build                 # zig-out/bin/zbox üretir
zig build -Doptimize=ReleaseSafe
zig build test            # birim testleri
zig build run -- echo merhaba
```

C kaynakları `build.zig` içinde `mod.addCSourceFile(...)` ile otomatik
derlenir ve `link_libc = true` ile libc'ye bağlanılır. `zig cc` de kullanılabilir:

```sh
zig cc -O2 csrc/*.c src/main.zig ...   # (bkz. zig build; manuel derleme gerekmez)
```

## Kullanım

Tek binary, çok davranış. Applet şu yollarla seçilir:

```sh
zbox <applet> [args...]      # zbox cat dosya
zbox-<applet> [args...]      # zbox-cat dosya
<applet> [args...]           # applet adıyla sembolik link (symlink) ile
```

ZBox seçenekler:

```sh
zbox --list          # tüm applet'leri listele
zbox --help          # kullanım
zbox --version       # sürüm (ZBox 0.1.2)
zbox --install DIR   # tüm applet'ler için DIR içinde symlink'ler oluştur
```

Symlink kurulumu örneği:

```sh
zig build
zbox --install /usr/local/bin    # veya: ./zig-out/bin/zbox --install bin
# sonra doğrudan: cat dosya, ls -l, mkdir -p ...
```

## Statik derleme (glibc + musl libc)

Zig'in gömülü clang'i ile **glibc** ve **musl** libc hedefleri temiz derlenir;
**statik (fully static) bağlama** desteği vardır. libc'den bağımsız olması için
NSS'e dayanılmaz: `/etc/passwd` ve `/etc/group` doğrudan C'de okunur
(`getpwnam`/`getgrnam`/`getpwuid` kullanılmaz).

```sh
# --- dinamik (varsayılan) ---
zig build                                 # native glibc, dynamic
zig build -Dtarget=x86_64-linux-gnu       # glibc, dynamic
zig build -Dtarget=x86_64-linux-musl      # musl, dynamic

# --- statik ---
zig build -Dstatic                        # native + static
zig build -Dtarget=x86_64-linux-musl -Dstatic   # musl, static

# her iki libc için statik binary üret + doğrula:
zig build static                          # zbox-glibc-static + zbox-musl-static
make static                               # veya
sh scripts/build-static.sh
sh scripts/verify-static.sh               # `ldd` static kontrolü + smoke test
```

Çıktılar: `zig-out/bin/zbox`, `zig-out/bin/zbox-glibc-static`,
`zig-out/bin/zbox-musl-static`.

> **glibc + statik notu:** Zig, `-Dtarget=x86_64-linux-*gnu*` cross hedefi +
> `-Dstatic` kombinasyonunu reddeder ("libc of the specified target requires
> dynamic linking"). **glibc statik** için `-Dtarget` vermeyin (native glibc +
> `-Dstatic`, sistemde `libc.a` gerekir) ya da `zig build static` kullanın.
> **musl** hedefi dinamik ve statik çalışır; musl statik varsayılandır.

## Applet'ler (v0.1.2, 70 applet)

**Dosya/dizin:** `cat` `cp` `ls` `ln` `mkdir` `mv` `pwd` `readlink`
`realpath` `rm` `rmdir` `sync` `touch` `chmod` `chown` `chgrp`
`stat` `du` `df` `mktemp` `unlink` `mkfifo`

**Metin/akış:** `echo` `printf` `head` `tail` `wc` `grep` `sort` `uniq`
`tr` `tee` `seq` `clear` `tac` `rev` `nl` `fold` `cut` `paste` `base64`
`cmp` `strings`

**Checksum:** `md5sum` `sha1sum` `sha256sum` `sha512sum`

**Sistem/çevre:** `true` `false` `sleep` `yes` `uname` `hostname` `whoami`
`id` `env` `printenv` `date` `kill` `killall` `sync` `nproc` `tty`

**Süreç/yardımcı:** `kill` `killall` `expr` `xargs`

**Yol:** `basename` `dirname`

**Arama/test:** `find` `which` `test` `[`

**C ile yazılan applet'ler:** `true` `false` `yes` `sleep` `basename`
`dirname` `uname` `hostname` `whoami` `date` `printenv` (geri kalanı Zig).

Tam liste: `zbox --list`. `test`/`[` temel dosya/string/sayı testlerini
destekler; `chmod` octal + basit sembolik modlar; `grep` substring eşleme
(henüz regex motoru yok); `find` `-name` (glob) + `-type`; `kill` sinyal
adları/numaraları; checksum'lar Zig `std.crypto` ile (MD5/SHA-1/SHA-256/SHA-512);
`xargs` `fork`+`execvp`+`waitpid`.

## Mimari

```
ZBox/
├── build.zig            # Zig build; C kaynaklarını derler, libc'ye bağlar
├── build.zig.zon
├── include/zbox.h       # C API (Zig <-> C sınırı)
├── csrc/
│   ├── zbox_c.c         # C shims: stat/lstat, opendir/readdir, touch,
│   │                    #   copy_file, passwd/group çözümleme, version
│   └── applets_c.c      # tamamen C applet'leri
└── src/
    ├── main.zig         # giriş noktası + applet dispatch + symlink kurulum
    ├── applets.zig      # Zig applet'leri + applet registry
    ├── sys.zig          # libc extern'leri + sabitler + sys shim'leri
    └── util.zig         # çıktı, format, okuma, glob, yol yardımcıları
```

### Geliştirmeye Katkı Sağlama

1. Zig applet: `src/applets.zig` içinde
   `fn appletX(args: []const [:0]const u8, alloc: std.mem.Allocator) u8` yaz.
2. Registry'ye ekle: `.{ .name = "x", .func_zig = appletX, .help = "..." }`.
3. (Opsiyonel) C applet: `csrc/applets_c.c` içinde
   `int zbox_applet_x(int argc, char **argv)`, header'da bildir,
   registry'ye `.kind = .c, .func_c = zbox_applet_x` ile ekle.

## Lisans

MIT. Bkz. [LICENSE](LICENSE).
