<p align="center"><img src="docs/icon.png" width="128" alt="Gloss icon"></p>

# Gloss

Gloss is a macOS app that translates words while you read. Hold Option and select words in a book. Gloss shows the
translation above the words.

![Gloss in Apple Books. A sentence is selected, and a small bubble above it shows the translation. Then the settings show the colors of the bubble.](docs/overview.webp)

- Gloss translates on your Mac with a local model, or online with your own API key.
- Gloss reads the full sentence to find the correct meaning. In a book about physics, "current" becomes "struja"
  (electricity) in Serbian, not "trenutni" (at this time).
- Gloss can translate from almost all languages into 31 languages. Most of our tests were
  from English into Serbian.

## What you need

| Item | When you need it | How to get it |
| --- | --- | --- |
| macOS 26 or later | Always | |
| [Ollama](https://ollama.com/download/mac) | To translate on your Mac | Download the app, or run `brew install --cask ollama-app` |
| A local model | To translate on your Mac | Click **Download** in the settings of Gloss |
| An API key | To translate online | Get a key from Claude, or from a service with an OpenAI-compatible API |

You need Ollama and a local model, or an API key. You do not need both.

## Install

Run this command in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/djordjejanjic/gloss/main/install.sh | sh
```

The command downloads the newest release, does a check of its checksum, and puts Gloss in `/Applications`. You can
read [the script](install.sh) before you run it.

If you use [Homebrew](https://brew.sh), you can run this command as an alternative:

```sh
brew install --cask djordjejanjic/tap/gloss
```

Apple notarized Gloss. This means that Apple did a check of the app for malicious software. Gloss is not in the App
Store.

If you do not want to use Terminal, download `Gloss.zip` from the
[newest release](https://github.com/djordjejanjic/gloss/releases/latest). Open it and move Gloss to the Applications
folder.

## Set up

1. Open Gloss. The settings window opens.
2. Next to **Accessibility**, click **Allow…**.
3. In System Settings, set the switch for Gloss to on.
4. Next to **Screen Recording**, click **Allow…** and set the switch to on. We recommend this permission.
5. If macOS tells you to open Gloss again, do so.
6. In the settings of Gloss, select the language of your book in **Book language**. Select your language in
   **Translate into**.
7. If the settings show **Ollama is not installed**, click **Get Ollama**. Install Ollama and open it one time.
8. Next to **This model is not on your Mac yet**, click **Download**.
9. Click **Try it** to make sure that the translation works.

To use an API key and not a local model, do not do steps 7 and 8. Refer to [Use an API key](#use-an-api-key).

## Translate

1. Hold Option.
2. Select the words with the pointer. For one word, you can double-click it.
3. Release the mouse button. The translation comes into view above the words.

To close the translation, press Esc, click, or scroll.

### Why we recommend Screen Recording

Gloss first asks the app for the text that you selected. Some apps do not always give this text. Apple Books is one of
them. Gloss then takes a picture of the screen and reads the words from it.

With this permission, Gloss can also read text that you cannot select, for example a label in a figure or a scanned page.
Hold Option and drag across the text.

If you do not give this permission, some selections show a message and no translation. The first time that Gloss reads
the screen, macOS can use approximately 30 seconds to prepare.

### Book language

When an app gives the text that you selected, Gloss finds the language of the text itself. When Gloss reads the text from
the screen, it must know the language of the book. Set it in **Book language**. You can select one of 28 languages.

For English, French, German, Italian, Portuguese, and Spanish, Gloss has a second method to read the screen. For the
other languages, macOS must prepare first. If a message tells you this, wait approximately 30 seconds and select the
words again.

This setting does not change the language that Gloss translates into. Gloss can translate into Serbian from each of these
languages. Only for a book that is written in Serbian Latin, select **Czech**, because macOS cannot read Serbian from the
screen. Gloss can then read some letters incorrectly, for example "đ".

## Select a model

We recommend **Hy-MT3 7B**. It gave the best translations in our tests of small models.

| Model | Download | Memory | Use it when |
| --- | --- | --- | --- |
| **Hy-MT3 7B** (recommended) | 5.1 GB | 6 GB | Your Mac has 16 GB of memory or more |
| Hy-MT3 1.8B | 1.9 GB | 2 GB | Your Mac has less memory. This model is frequently incorrect for single words |

Ollama removes the model from memory after 5 minutes without a translation. The model list also shows the other models
that you have in Ollama. We did not test them.

A local model can make errors. If a translation is important, do a check with a different source.

## Use an API key

1. In the settings, set **Translate with** to **Claude** or **OpenAI-compatible**.
2. Enter your API key.
3. If you use an OpenAI-compatible service, enter its address and the name of a model.
4. If you use Claude, select a model. Haiku is the fastest and has the lowest price.
5. Click **Try it**.

The service can charge you for each translation.

## Your data

- With a local model, the text stays on your Mac.
- With an API key, Gloss sends the selected words and the sentence around them to the service that you selected.
- Gloss keeps your API key in the macOS Keychain.
- Gloss uses a picture of the screen only when it cannot get the selected text. It does not save or send the picture.
- Gloss does not collect data about you.

## Correct a problem

| Problem | What to do |
| --- | --- |
| No translation comes into view | Make sure that the Accessibility permission is on, and that you hold Option before you select |
| "Gloss did not get this text from the app" | Give the Screen Recording permission. Then open Gloss again |
| The permission is on, but Gloss shows **Allow…** | In System Settings, remove Gloss from the list of that permission. Then click **Allow…** again |
| "Ollama is not running" | Open Ollama, or run `ollama serve` in Terminal |
| Option does a different task in your app | In the settings, set **Hold while selecting** to a different key |
| The first translation is slow | Wait. Ollama puts the model into memory first |

## Update or remove Gloss

To update Gloss, run the install command again. If you installed Gloss with Homebrew, run `brew upgrade --cask gloss`.
Your permissions and settings stay the same.

Version 0.1.0 had a different signature. If you update from version 0.1.0, give the permissions again one time.

To remove Gloss and the recommended model, quit Gloss and run these commands:

```sh
rm -rf /Applications/Gloss.app
ollama rm hy-mt3-7b
```

## Build from source

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/djordjejanjic/gloss.git
cd gloss
xcodegen generate
xcodebuild -project Gloss.xcodeproj -scheme Gloss -configuration Release -derivedDataPath build/release build
open build/release/Build/Products/Release/Gloss.app
```

- To run the tests, use `xcodebuild -project Gloss.xcodeproj -scheme Gloss -derivedDataPath build/dd test`.
- To make the files for a release, use `Tools/release.sh`.
- To sign with your own certificate, read `Config/Signing.xcconfig`.

| File | Function |
| --- | --- |
| `Sources/Controller.swift` | Finds the selection and shows the translation |
| `Sources/SelectedText.swift` | Gets the selected text from the other app |
| `Sources/ScreenPicture.swift` | Takes a picture of the screen around the words |
| `Sources/Ollama.swift` | Downloads the local model and sends the text to it |
| `Sources/Overlay.swift` | Draws the bubble |
| `Shared/Reader.swift` | Reads the text in a picture |
| `Shared/Page.swift` | Finds words, lines and columns in this text |
| `Shared/Translator.swift` | Sends the text to Claude or an OpenAI-compatible service |
| `Phone/` | The iPhone app |

## Try the iPhone version

The iPhone version is new, and you must build it from source. An iPhone app cannot read the text in a different app.
Thus a shortcut takes a screenshot and gives it to Gloss. You then select the words in the picture.

Gloss can translate on the iPhone itself, without a network. This needs an iPhone with 8 GB of memory or more, and a
4.2 GB download. On a different iPhone, use an API key.

1. Connect your iPhone to your Mac.
2. In Terminal, run `Tools/get-llama.sh` and `xcodegen generate`. The script gets the software that runs the model.
   Then open `Gloss.xcodeproj` in Xcode, select the **GlossPhone** scheme and your team, and click **Run**.
3. In the Shortcuts app, make a new shortcut.
4. Add the action **Take Screenshot**.
5. Add the action **Translate from Picture** from Gloss.
6. Set the Action button or Back Tap to this shortcut in the Settings app.
7. In Gloss, select the language of your book and your language.
8. Tap **Download** and wait until the model is on your iPhone. If you use an API key, enter it and do not download the
   model.
9. Tap **Try it**.

To translate, start the shortcut while you read. Then drag your finger across the words, or tap one word. To go back to
your book, swipe right along the bottom edge of the screen.

Gloss does not save the screenshot, and removes it when you go out of the app.

The model uses memory only while you translate. Gloss removes it from memory when you go out of the app, or after
30 seconds without a translation. It loads the model again when you need it, which takes a few seconds.

The iPhone uses [a smaller version](https://huggingface.co/mradermacher/Hy-MT3-7B-i1-GGUF) of the model that we recommend
for the Mac. Its translations were almost the same in our tests.

## License

Gloss has the [MIT license](LICENSE). Ollama and the models have their own licenses.
