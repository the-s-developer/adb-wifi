# ADB WiFi

Telefonla Mac arasındaki kablosuz adb bağlantısını (port 5555) menü çubuğundan izleyen küçük bir Mac uygulaması.
Mac uykudan uyanınca ya da ağ değişince bağlantının koptuğunu fark eder ve yeniden bağlanır.

## Nasıl çalışır

- Mac telefonun hotspot'una bağlıyken telefonun IP adresi Mac'in **varsayılan ağ geçidi** (gateway) oluyor.
  Uygulama bu adresi her kontrolde yeniden bulur (hotspot her açılışta farklı bir alt ağ seçebiliyor).
- 10 saniyede bir `adb devices` ve `adb shell echo` ile bağlantının gerçekten canlı olup olmadığını kontrol eder.
  Bağlantı koptuktan sonraki ilk dakika boyunca ve Mac uyandıktan sonra 3 saniyede bir dener.
- **Otomatik yeniden bağlan** anahtarı açıksa kopan bağlantıyı kendisi kurar. Kapalıysa (manuel mod) yalnızca durumu gösterir;
  **Şimdi bağlan** düğmesiyle elle bağlanırsın. **Bağlantıyı kes** otomatik modu da kapatır.
- Telefon yeniden başlarsa 5555 portu kapanır (`adb tcpip` ayarı silinir). O sırada telefon USB ile takılıysa
  uygulama `adb tcpip 5555` komutunu kendisi çalıştırıp yeniden bağlanır.

Menü çubuğu simgesi:

| Simge | Durum |
| --- | --- |
| Dalgalı telefon | Bağlı |
| Dönen oklar | Bağlanıyor |
| Üstü çizili telefon | Bağlı değil / telefona ulaşılamıyor / ağ yok |
| Ünlemli telefon | Port kapalı, telefonda onay bekleniyor ya da adb bulunamadı |

## Derleme ve kurulum

Xcode (ya da Command Line Tools) ve Android SDK platform-tools gerekir. Uygulama adb'yi
`~/Library/Android/sdk/platform-tools/adb`, `$ANDROID_HOME`, `/opt/homebrew/bin` veya `/usr/local/bin` içinde arar.

```bash
./build.sh            # build/ADB WiFi.app oluşturur
./build.sh --install  # ~/Applications'a kopyalar ve başlatır
```

Mac açıldığında kendiliğinden başlaması için paneldeki **Oturum açılışında başlat** anahtarını aç.

## Notlar

- macOS bir kez "yerel ağdaki aygıtları bulma ve onlara bağlanma" izni sorabilir: **İzin Ver** de.
  Reddedersen bağlantı "No route to host" hatasıyla başarısız olur; izni
  Sistem Ayarları › Gizlilik ve Güvenlik › Yerel Ağ bölümünden açıp `adb kill-server` çalıştır.
- Telefondaki "hotspot'u otomatik kapat" ayarı açıksa Mac uyurken hotspot kapanabilir; o zaman Mac'in
  yeniden bağlanabilmesi için hotspot'u tekrar açman gerekir.
- Olay kaydını terminalden izlemek için:

```bash
log stream --predicate 'subsystem == "local.ADBWiFi"' --info
```
