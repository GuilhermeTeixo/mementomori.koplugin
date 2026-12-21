# Memento Mori — life in weeks for KOReader

A small KOReader plugin that shows your life as a grid of weeks: one square
per week, one row per year. Weeks already lived are filled, the current week
is highlighted, and the weeks ahead are just outlines. It can also generate
the calendar as your sleep screen image, regenerated only when the week
actually changes.

Inspired by "life in weeks" calendars such as
[memento-mori-calendar](https://memento-mori-calendar.netlify.app/calendar).

<p align="center">
  <img src="preview.png" width="45%" alt="Memento Mori calendar, light theme">
  <img src="preview-dark.png" width="45%" alt="Memento Mori calendar, dark theme">
</p>

*Light and dark themes, rendered off-device with a sample birth date
(1990-01-01) and a 90-year expectancy. On e-ink it looks like this,
minus the simulation.*

## Features

- Full-screen weeks calendar (52 columns per year), tap or Back to close
- Extra breathing room every 10 rows (one decade), with decade numbers
  (0, 10, 20...) in the left margin
- Set your birth date once; lived weeks are recalculated from the system
  date every time you open it
- Life expectancy: custom value (default 90 years) or the world
  average (73.3 years, UN World Population Prospects 2024)
- Footer formats: years + weeks, years only, or weeks only
- Light and dark themes, adjustable margin (compact / normal / wide);
  every visual choice
  opens a full-screen preview, tap to go back to the menu
- Sleep screen: renders the calendar to a PNG in
  `<KOReader data folder>/memento_mori/screensaver.png` for KOReader's
  native "image from folder" sleep screen; once enabled, it only
  regenerates when the week actually changes, so suspending stays fast
- Registered as a KOReader action, so you can bind it to a gesture, a
  hardware key or the quick menu
- Interface in 11 languages (Portuguese, English, Spanish, French,
  German, Italian, Dutch, Polish, Russian, Japanese and Chinese),
  following your KOReader language; adding one is just another block in
  `mementomori_l10n.lua`

Your birth date is stored only in KOReader's own settings on your device.
Nothing leaves the device; there is no network code in the plugin.

## Install

1. Download `mementomori.koplugin.zip` from the Releases page and unzip it.
2. Copy the `mementomori.koplugin` folder into KOReader's `plugins` folder:
   - Kindle: `koreader/plugins/`
   - Kobo: `.adds/koreader/plugins/`
   - Android: `plugins/` inside the KOReader folder
3. Restart KOReader. If the menu doesn't appear, check that the plugin is
   enabled under **Plugin management**.
4. Open **Tools → More tools → Memento Mori (life in weeks)**, set your
   birth date, and view the calendar.

## Sleep screen setup

KOReader doesn't let plugins register a new sleep screen type, so the
plugin writes a PNG and you point the native setting at it:

1. In the plugin menu, choose **Set up as sleep screen**. It generates the
   image and shows the exact folder path on your device.
2. Go to **Settings → Screen → Sleep screen**, choose **Image from
   folder**, and select that folder.
3. From then on, the image is regenerated automatically whenever the
   week changes, so the highlighted week is always current — and only
   then, so suspending doesn't pay for a PNG nobody needs.
   **Generate image now (show path)** does the same on demand.

Note: on the one suspend per week where the image is regenerated,
generating the PNG may add roughly half a second to a second on older
Kindles. Every other suspend skips it entirely.

## Menu

Tools → More tools → Memento Mori (life in weeks)

- View weeks calendar
- Date of birth
- Life expectancy (world average or custom)
- Appearance
  - Margin (compact / normal / wide)
  - Theme (light / dark)
  - Footer format (years + weeks / years only / weeks only)
  - Preview
- Set up as sleep screen
- Generate image now (show path)

Choosing a margin, theme, footer format or life expectancy opens the
calendar full-screen as a preview; tap to go back to the menu.

## Status

Early release. Developed and tested on a Kindle; other devices should work
(anything running KOReader), but reports are welcome — especially about
the sleep screen image on other devices.

## License

Memento Mori is free software, licensed under the
[GNU Affero General Public License v3.0 or later](LICENSE)
(AGPL-3.0-or-later), the same license as KOReader itself.

---

# Memento Mori — vida em semanas para o KOReader

Plugin pequeno para o KOReader que mostra sua vida como uma grade de
semanas: um quadrado por semana, uma linha por ano. Semanas vividas são
preenchidas, a semana atual tem destaque e as futuras são só contorno.
Também gera o calendário como imagem da tela de descanso, regenerada
só quando a semana realmente vira.

## Recursos

- Calendário em tela cheia (52 colunas por ano); toque ou Back fecha
- Respiro extra a cada 10 linhas (uma década), com os números das
  décadas (0, 10, 20...) na margem esquerda
- Data de nascimento informada uma vez; as semanas vividas são
  recalculadas com a data do sistema a cada abertura
- Expectativa de vida personalizada (padrão 90 anos) ou média mundial
  (73,3 anos, ONU World Population Prospects 2024)
- Rodapé em anos + semanas, só anos ou só semanas
- Temas claro e escuro, margem ajustável (compacta / normal / ampla);
  cada escolha visual
  abre uma pré-visualização em tela cheia, toque pra voltar ao menu
- Tela de descanso via PNG para a opção nativa "imagem de uma pasta"
  do KOReader, regenerado só quando a semana vira
- Ação registrada no KOReader: dá pra ligar num gesto, tecla ou menu
  rápido
- Interface em 11 idiomas (português, inglês, espanhol, francês,
  alemão, italiano, holandês, polonês, russo, japonês e chinês),
  seguindo o idioma do KOReader

A data de nascimento fica só nas configurações do KOReader, no seu
aparelho. Nada sai do dispositivo; o plugin não tem código de rede.

## Instalação

1. Baixe `mementomori.koplugin.zip` nas Releases e descompacte.
2. Copie a pasta `mementomori.koplugin` para a pasta `plugins` do
   KOReader (Kindle: `koreader/plugins/`; Kobo:
   `.adds/koreader/plugins/`).
3. Reinicie o KOReader e abra **Ferramentas → Mais ferramentas →
   Memento Mori (vida em semanas)**. Se o menu não aparecer, confira se
   o plugin está habilitado em **Gerenciamento de plugins**.
4. Informe sua data de nascimento e veja o calendário.

Para a tela de descanso: no menu do plugin, **Configurar como tela de
descanso** gera a imagem e mostra o caminho; depois aponte
**Configurações → Tela → Tela de descanso → Imagem de uma pasta** para
essa pasta. A imagem se atualiza sozinha quando a semana vira.

## Menu

Ferramentas → Mais ferramentas → Memento Mori (vida em semanas)

- Ver calendário de semanas
- Data de nascimento
- Expectativa de vida (média mundial ou personalizada)
- Aparência
  - Margem (compacta / normal / ampla)
  - Tema (claro / escuro)
  - Formato do rodapé (anos e semanas / só anos / só semanas)
  - Pré-visualização
- Configurar como tela de descanso
- Gerar imagem agora (ver caminho)

Ao escolher margem, tema, formato do rodapé ou expectativa de vida, o
calendário abre em tela cheia como pré-visualização; toque para voltar
ao menu.

## Estado

Primeira versão. Desenvolvido e testado num Kindle; outros aparelhos
com KOReader devem funcionar, mas relatos são bem-vindos — em especial
sobre a imagem da tela de descanso em outros dispositivos.

## Licença

O Memento Mori é software livre, licenciado sob a
[GNU Affero General Public License v3.0 ou posterior](LICENSE)
(AGPL-3.0-or-later), a mesma licença do KOReader.
