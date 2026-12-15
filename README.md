# Memina

Memina is an iPhone app that helps you remember what you agreed to in a conversation.

> “I’ll send Maya the print list by 7 PM.”

Check **Home** for the deadline. Open the conversation in **Talks** to see which frames you chose for the exhibition. Find Maya in **People** to see when you’re meeting at the studio.

<p align="center">
  <img src="assets/home.png" width="31%" alt="Home shows today’s tasks, including the print list due at 7 PM, and the next meeting.">
  &nbsp;
  <img src="assets/talk.png" width="31%" alt="The photo exhibition conversation includes a summary, a task, a meeting and a decision.">
  &nbsp;
  <img src="assets/people.png" width="31%" alt="Maya’s entry in People shows the print list and Friday’s studio meeting.">
</p>

*The screenshots use fictional people and conversations. A fresh install starts with an empty library.*

## Memina band

We’re building a wristband so you can record a conversation with your phone in your pocket. These KiCad renders show both sides of our 38 × 32 mm prototype board. Some components use simplified 3D models.

![Front and back of the Memina band prototype circuit board](assets/memina-band.png)

## Run the iPhone app

You’ll need a Mac with Xcode 26 and an iPhone or simulator running iOS 26 or later.

```sh
git clone https://github.com/heyoomie/memina-live.git
open memina-live/ios/Memina.xcodeproj
```

Select the **Memina** scheme, choose an iPhone simulator, and press **⌘R**. To run on your own iPhone, select your signing team in Xcode.

To record on iPhone, open **Talks → Record talk** and allow microphone access. Without a paired server, recordings stay on your phone in **Talks**.

When you pair a compatible server, Memina sends new recordings to it for transcription, speaker identification, summaries, and suggested tasks. Chatting with Mi also requires a server.

This repository contains the iPhone app. The server, AI models, and hardware design files are separate.
