# ADB WiFi

Telefonla Mac arasındaki kablosuz adb bağlantısını (port 5555) menü çubuğundan izleyen küçük bir Mac uygulaması.
Mac uykudan uyanınca ya da ağ değişince bağlantının koptuğunu fark eder ve yeniden bağlanır.

## Nasıl çalışır

- Uygulama yalnızca Mac bir Android telefonun hotspot'una bağlıyken çalışır. Bunu hotspot'un DHCP yanıtındaki
  `ANDROID_METERED` işaretinden anlar (telefon interneti mobil veriden paylaşırken gönderilir). Başka bir ağdayken
  hiçbir adb komutu çalıştırmaz.
- Telefonun IP adresi o ağın **ağ geçididir** (gateway). Hotspot her açılışta farklı bir alt ağ seçebildiği için
  uygulama adresi her kontrolde yeniden bulur.
- Varsayılan olarak 30 saniyede bir `adb devices` ve `adb shell echo` ile bağlantının gerçekten canlı olup olmadığını
  kontrol eder. Sıklık paneldeki **Kontrol sıklığı** menüsünden 10 sn ile 60 dk arasında seçilir.
- Otomatik yeniden bağlanma açıkken, Mac uyandıktan, ağ değiştikten ya da bağlantı koptuktan sonraki ilk 1–1,5 dakika
  boyunca seçilen sıklıktan bağımsız olarak 3 saniyede bir dener.
- **Otomatik yeniden bağlan** anahtarı açıksa kopan bağlantıyı kendisi kurar. Kapalıysa (manuel mod) yalnızca durumu gösterir;
  **Şimdi bağlan** düğmesiyle elle bağlanırsın. **Bağlantıyı kes** otomatik modu da kapatır.
- Telefon yeniden başlarsa 5555 portu kapanır (`adb tcpip` ayarı silinir). O sırada telefon USB ile takılıysa
  uygulama bir sonraki kontrolde `adb tcpip 5555` komutunu kendisi çalıştırıp yeniden bağlanır.
- **USB ile 5555'i aç** düğmesi bunu elle yapar: USB ile takılı telefonda `adb tcpip 5555` çalıştırıp hotspot üzerinden bağlanır.
- **adb'yi yeniden başlat** düğmesi adb sunucusunu yeniden başlatıp bağlanır. Android Studio dahil tüm adb bağlantıları kopar.
- Arayüz İngilizce ve Türkçe. Varsayılan olarak sistem dilini izler; paneldeki **Dil** menüsünden değiştirilebilir.

Menü çubuğu simgesi:

| Simge | Durum |
| --- | --- |
| Dalgalı telefon | Bağlı |
| Dönen oklar | Bağlanıyor |
| Üstü çizili telefon | Bağlı değil / telefona ulaşılamıyor / Mac telefonun hotspot'unda değil |
| Ünlemli telefon | Port kapalı, telefonda onay bekleniyor ya da adb bulunamadı |

## Kurulum

1. [Releases](https://github.com/the-s-developer/adb-wifi/releases) sayfasından `ADB-WiFi-<sürüm>.dmg` dosyasını indir,
   aç ve **ADB WiFi**'yi **Applications** klasörüne sürükle.
2. Uygulama Apple tarafından onaylanmadığı (notarize edilmediği) için macOS ilk açılışı engeller.
   Sistem Ayarları › Gizlilik ve Güvenlik bölümünde **Yine de Aç**'a bas ya da terminalde şunu çalıştır:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/ADB WiFi.app"
   ```

3. Telefonda kablosuz modu bir kez USB üzerinden aç: `adb tcpip 5555`.
4. Mac açıldığında kendiliğinden başlaması için paneldeki **Oturum açılışında başlat** anahtarını aç.

Gereksinimler: macOS 13 veya üstü (Apple silicon ya da Intel) ve Android SDK platform-tools. Uygulama adb'yi
`~/Library/Android/sdk/platform-tools/adb`, `$ANDROID_HOME`, `/opt/homebrew/bin` veya `/usr/local/bin` içinde arar.

## Kaynaktan derleme

Xcode gerekir.

```bash
./build.sh            # build/ADB WiFi.app oluşturur (universal)
./build.sh --install  # /Applications'a kopyalar ve başlatır
./build.sh --package  # release için build/ içine .dmg ve .zip yazar
```

İkon `Scripts/make-icon.swift` ile çiziliyor; değiştirince yeniden üretmek için:

```bash
swift Scripts/make-icon.swift Resources/AppIcon.icns
```

## Notlar

- macOS bir kez "yerel ağdaki aygıtları bulma ve onlara bağlanma" izni sorabilir: **İzin Ver** de.
  Reddedersen bağlantı "No route to host" hatasıyla başarısız olur; izni
  Sistem Ayarları › Gizlilik ve Güvenlik › Yerel Ağ bölümünden açıp `adb kill-server` çalıştır.
- Telefondaki "hotspot'u otomatik kapat" ayarı açıksa Mac uyurken hotspot kapanabilir; o zaman Mac'in
  yeniden bağlanabilmesi için hotspot'u tekrar açman gerekir.
- Olay kaydını terminalden izlemek için:

```bash
/usr/bin/log stream --predicate 'subsystem == "local.ADBWiFi"' --info
```
