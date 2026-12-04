# Prompt Beautifier — LLM Brief & Preset / Standard Design Guide

> **Bu dokümanın amacı:** Başka bir LLM'e **Prompt Beautifier** uygulamasının nasıl çalıştığını eksiksiz anlatmak ve ondan uygulama için yüksek kaliteli **Preset (System Prompt)** + **Output Standard** + **Additional Prompt Structure Rules** tasarlamasını istemektir.

---

## 1. Uygulama Ne Yapar?

**Prompt Beautifier**, yerel bir **macOS Menu Bar (SwiftUI + AppKit)** uygulamasıdır. Kullanıcı herhangi bir macOS uygulamasında (tarayıcı, IDE, terminal, AI sohbet ekranı, ComfyUI, notlar vb.) taslak bir prompt yazdığında (çoğunlukla Türkçe veya karışık/dağınık notlar), kopyala-yapıştır döngüsüne girmeden metni anında hedef modele gönderir, **yalnızca saf/temizlenmiş final prompt'u** ayıklar ve doğrudan seçili metnin yerine geri yapıştırır.

### Tetikleme Yolları
1. **`⌘A` (Select All) Yüzer Pill:** Herhangi bir TextField/TextArea içinde `⌘A` yapıldığında alanın hemen yanında odak çalmadan yüzer bir araç çubuğu açılır; tek tıkla **Beautify** (seçili metnin üstüne direkt yapıştır), **Preset seç**, **Model değiştir** veya **HUD Önizleme** yapılır.
2. **Global Kısayol (`⌃⌥B`):** Seçili metni yakalar ve Preview HUD veya Direkt Yapıştır (Turbo) modunda çalıştırır.
3. **macOS Sağ Tık (`Services → Prompt Beautifier`):** Doğrudan bir preset veya `Choose Preset…` ile tüm özel preset'ler arasından seçim.
4. **Studio Penceresi:** Aranabilir SQLite geçmişi (orijinal ↔ dönen ↔ reasoning), **DeepSeek vs GLM yan yana karşılaştırma**, Preset Editörü ve Ayarlar.

---

## 2. Kullanılan Platformlar ve Modeller

Uygulama iki OpenAI-uyumlu platform arasında tek tıkla geçiş yapar:
- **Web Bridge:** Yerel `venice-bridge` (`127.0.0.1:18891/v1`)
- **Venice API:** Doğrudan `https://api.venice.ai/api/v1` (`include_venice_system_prompt: false` ile sistem prompt'u kirletilmez)

### Sansürsüz (Uncensored) Metin Modelleri
- **Birincil Modeller:**
  - `deepseek-v4-1-flash-uncensored` (DeepSeek V4.1 Flash 1017 Uncensored)
  - `z-ai-glm-5-3-flash` (GLM 5.3 Flash Uncensored)
- **Diğer Sansürsüz Metin Modelleri:**
  - `olafangensan-glm-4.7-flash-heretic`
  - `venice-uncensored-1-2`
  - `venice-uncensored-role-play`

### Reasoning (Düşünme) Ayarı
- `Off` | `Low` | `Medium` | `High`
- Reasoning açıkken modelin `reasoning_content` ve `<think>...</think>` blokları uygulama tarafından **ana çıktıdan otomatik olarak ayrılır**; böylece yapıştırılan prompt asla düşünme metniyle kirlenmez.

---

## 3. Uygulamanın LLM'e Gönderdiği System Prompt Yapısı

Her **Preset** şu alanlara sahiptir:

| Alan | Açıklama |
|---|---|
| `name` | Preset adı (örn. `AI Coding / Agent`, `Visual / Image Gen`, `Clean English`, `Raw / Uncensored EN`) |
| `description` | Kısa açıklama |
| `targetLanguage` | Hedef çıktı dili (varsayılan: `English`) |
| `temperature` | Yaratıcılık seviyesi (`0.0 – 1.2`, kod/teknik için `0.2–0.35`, görsel için `0.5–0.7`) |
| `maxTokens` | Maksimum token (`256 – 4096`) |
| `systemPrompt` | **Beautifier Rules** — Taslak metnin nasıl dönüştürüleceğini anlatan ana talimatlar |
| `customStandardRules` | **Additional Prompt Structure Rules (Opsiyonel)** — Çıktı prompt'unun kendi iç şablonu (örn. Markdown başlıkları, etiket sırası, negatif kısıtlar) |
| `outputStandard` | **Output Standard (Yakalama Kontratı)** — Uygulamanın LLM çıktısından saf prompt'u deterministik olarak ayıklamak için kullandığı sarmalayıcı format |

Uygulama çalışma anında LLM'e şu sırayla tek bir `system` mesajı yollar:

```text
<systemPrompt>

Target output language: <targetLanguage>.

ADDITIONAL STRUCTURE / PROMPT STANDARD:
<customStandardRules>   (varsa)

<outputStandard.contractInstruction>
```

---

## 4. Desteklenen Output Standartları (Deterministik Yakalama Formatları)

Uygulama, LLM'in *"Sure! Here is your rewritten prompt:"* veya *"İşte düzenlenmiş prompt:"* gibi sohbet önsözlerini **asla TextField'a yapıştırmamak** için 5 standart destekler ve çıktıyı **hem canlı stream sırasında hem bitişte** deterministik olarak ayıklar:

| Kod | Adı | LLM'den Beklenen Format | Ayıklama Mantığı | Ne Zaman Seçilmeli? |
|---|---|---|---|---|
| `strict_json` | **Strict JSON** *(varsayılan)* | `{"prompt": "<final prompt>"}` | JSON nesnesini bulur, `"prompt"` alanını parse eder (dışındaki tüm sohbet/fence atılır) | Kısa/orta uzunlukta her türlü metin; en yüksek yapıştırma güvenilirliği |
| `xml_tag` | **XML Tag** | `<final_prompt>...</final_prompt>` | İki etiket arasındaki saf metni alır; dışındaki her şey çöpe gider | Çok satırlı, içinde JSON/tırnak/kod bloğu geçen teknik prompt'lar |
| `markdown_block` | **Markdown Block** | ```` ```prompt\n...\n``` ```` | `prompt` kod bloğu içindeki metni alır | Yapılandırılmış Markdown prompt'lar |
| `marker_prefix` | **Marker** | `FINAL_PROMPT:\n...` | `FINAL_PROMPT:` işaretçisinden sonrasını alır | Hafif, tek satır ayırıcı gereken akışlar |
| `plain_clean` | **Plain Text** | Düz metin | Bilinen sohbet önsözlerini (`Here is...:`, `İşte...:`) ve dış tırnakları otomatik temizler | En basit düz çeviriler |

---

## 5. Bu Dokümanı Verdiğim LLM'den Ne İstiyorum?

Aşağıdaki kurallara göre benim için **Prompt Beautifier** uygulamasında doğrudan kullanabileceğim **Preset setleri ve Prompt Standartları** tasarla:

1. Her önerdiğin preset için şu 6 alanı net ve kopyalanabilir şekilde ver:
   - **Name**
   - **Target Language** + **Temperature** + **Recommended Model & Reasoning** (`deepseek-v4-1-flash-uncensored` veya `z-ai-glm-5-3-flash`, Reasoning: `Off/Low/Medium/High`)
   - **Output Standard** (`strict_json` / `xml_tag` / `markdown_block` / `marker_prefix` / `plain_clean`)
   - **System Prompt / Beautifier Rules** *(doğrudan uygulamanın editörüne yapıştırılacak İngilizce talimat)*
   - **Additional Prompt Structure Rules** *(çıktı prompt'unun kendi iç formatı / şablonu)*
   - **Örnek Girdi (Türkçe taslak) → Beklenen Çıktı (Saf İngilizce final prompt)**
2. **Kritik Kural:** Çıktı doğrudan kullanıcının seçili TextField'ının yerine yapıştırılacağı için, preset kuralları LLM'in asla sohbet cümlesi, açıklama, özür, uyarı veya meta-yorum üretmemesini sağlamalı; kullanıcının niyetini, teknik terimlerini, dosya yollarını ve kısıtlarını %100 korumalıdır.
3. Kullanım alanlarıma göre (ör. **AI Coding / Agent**, **Görsel / Video Üretimi (ComfyUI / Flux)**, **Araştırma / Analiz**, **Sansürsüz Teknik / Güvenlik**, **Kısa & Net İngilizce**) özelleştirilmiş, tekrarsız ve yüksek sinyal-gürültü oranlı standartlar üret.
