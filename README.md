# Memina

Memina helps you find the exact moment you agreed to do something. Record a conversation on iPhone, review the summary and tap a timestamp to hear the original words.

## Memina band

We are developing a wristband for gesture control. The goal is to mark a moment during a conversation with a small finger movement. Both boards are bench prototypes. We have yet to test gesture recognition on a physical band.

### [Neural Band V2.9](hardware/rigid-v2.9/kicad)

The rigid board brings together the signal converter, microcontroller, audio and power circuitry.

![Front and back of the Neural Band V2.9 board](assets/memina-band.png)

### [Flex V2.1](hardware/flex-v2.1/kicad)

Eighteen electrodes connect to six measurement channels. The [interface table](hardware/flex-v2.1/assembly/Interface.csv) maps the contacts to the connector.

![Skin contacts and routing on opposite sides of the flexible electrode board](assets/memina-flex.png)

Open each project's `.kicad_pro` file in KiCad 10. The renders show the intended geometry. The optional USB-C and flash memory 3D models are omitted. The iPhone code includes a simulated transport for testing without a band.

## iPhone app

<p align="center">
  <img src="assets/home.png" width="31%" alt="Home with today’s tasks and next meeting">
  &nbsp;
  <img src="assets/talk.png" width="31%" alt="A conversation with a summary, a task and a decision">
  &nbsp;
  <img src="assets/people.png" width="31%" alt="People and their upcoming plans">
</p>

You decide which suggestions become tasks or meetings. The screens above show examples. You can record audio and browse saved conversations on the phone alone. Transcription, summaries and Mi require a separate service that isn't included in this repository.

## Inside the project

| Directory | What you can explore |
| --- | --- |
| [ios](ios) | Audio capture, the library, people, plans, Mi and the band transport |
| [design](design) | SwiftUI components, typography, icons and motion used by the app |
| [hardware](hardware) | Schematics, board layouts, footprints and assembly tables for both prototypes |

## Build the iPhone app

Open [Memina.xcodeproj](ios/Memina.xcodeproj) in Xcode 26.6. Choose the **Memina** scheme and an iPhone running iOS 26 or later. Keep the sibling `design` folder in place. The project includes the local ThinkingOrbsKit package. For a physical device, choose your own signing team and a unique bundle identifier.

The public build keeps microphone recording and omits prerecorded voice clips. The external agent access service is a separate integration.

## Third-party components

Attribution and license files accompany the [design resources](design/DesignSystem/Resources) and [iPhone dependencies](ios/Vendor).

The SwiftUI design system is part of the Memina app. See the [SwiftPieces terms](design/DesignSystem/Resources/Licenses/SwiftPieces.txt) for the components used by the app.
