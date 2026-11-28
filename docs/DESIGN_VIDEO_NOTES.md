# Design video transcripts and review notes

Reviewed 25 November 2026 from six MP4 files supplied directly by the user. IDs V1–V6 follow the attachment order, **not** the earlier Instagram-link order. The videos and extracted frames are not committed to the repository.

## Transcription method and limits

Audio was transcribed locally with Whisper `base.en`. The text below is an **edited automatic transcript**, not a certified verbatim transcript: punctuation and obvious recognition errors were corrected using visible captions and examples. Timestamps are approximate speech-segment starts. A few segment boundaries exceeded the clip duration; only in-range start times are shown. Uncertain wording is bracketed. Sampled frames were reviewed throughout each clip; frame review does not measure animation smoothness or exact timing. No external transcription service received the media.

Spoken advice and promotional claims below belong to the creators. The separate [design principles](DESIGN_PRINCIPLES.md) defines how the advice applies to Ufuq, including accessibility safeguards and exceptions. Statements about laws, browser performance, view counts or product quality have not been independently verified.

## V1 — Give this to your AI agent-Follow these design rules in every UI you build-- Nested rounded corn.mp4

Duration: approximately 48 seconds.

### Edited transcript

- **00:00** Rounded corners inside rounded corners shouldn’t match. Make the inner radius equal the outer
- **00:04** radius minus padding. Solid hex borders can look ugly depending on the background,
- **00:08** use alpha borders and they’ll blend into whatever’s behind them.
- **00:11** Our eyes perceive brightness differently, so HSL isn’t optimal. Use OKLCH instead.
- **00:16** If your gradients look gray in the middle, add “in OKLCH” to stay vivid the whole way.
- **00:22** A thin icon looks sloppy beside bold text. Match the stroke to the font weight.
- **00:26** Fade out your carousels with a mask. When you swap icons, add a little blur to make the
- **00:31** transition more tasteful. Shadows barely show up in dark mode, so use lighter surfaces as a way to
- **00:36** add depth. On mobile, 100 VH can cause problems with Safari, use a DVH instead.
- **00:42** If your product shots have white backgrounds, use Multiply for blending to make the white disappear.
- **00:46** Follow for more.

### Review notes

**Visual observations:** Approximately 0–6 s compares nested corners; 6–11 s compares border treatment; 11–22 s demonstrates palette/gradient differences; 22–26 s pairs icon and type weight; 26–33 s shows carousel edge masking and an icon swap; 33–38 s compares dark surfaces; 38–42 s shows mobile viewport sizing; 42–48 s demonstrates image blending.

**Takeaway:** Tune geometry and optical consistency. The formula is appropriate for concentric shapes. Colour interpolation, CSS viewport units and blending need platform-specific judgment; see the shared guide.

## V2 — AI slop vs. senior designer.mp4

Duration: approximately 35.77 seconds.

### Edited transcript

- **00:00** There's a trend where designers are showing before and afters of AI slop turned into beautiful user interfaces.
- **00:05** This trend started when [name uncertain: Damir Sokolovsky] posted this video on X,
- **00:09** where he showed the exact steps of turning a slop dashboard design into a modern UI that looks like a senior designer made it.
- **00:15** It’s amassed over 1 million views by curious designers trying to figure out how to get better design output from AIs like Claude Code,
- **00:21** and he said he's going to release a skill that packages his design principles.
- **00:25** Other designers have also posted similar before and afters of mobile app designs, web designs, and more.
- **00:31** I post videos all about getting better AI design output, so follow me if you want to learn more.

### Review notes

**Visual observations:** The clip presents dashboard and mobile before/after examples, including a dense purple/glowing dashboard compared with a more restrained interface. It discusses a design trend and a forthcoming skill rather than teaching a reproducible step-by-step workflow.

**Takeaway (our interpretation):** Review hierarchy and unnecessary decoration against concrete references. View counts and attribution are the speaker’s claims, not independently verified facts; this clip does not establish a ban on purple or mandate a particular skill.

## V3 — Comment “unslop” for my unslop skill 🧹#uiux #uidesign #claude #tech #designengineering.mp4

Duration: approximately 38.63 seconds.

### Edited transcript

- **00:00** Delete filler badges, drop redundant labels, unitalicize the random word in your header.
- **00:05** Only use mono where necessary. Use a design system. Show the actual product.
- **00:10** Enlarge the main feature. Group with spacing. Add specificity to your headline. Emphasize the CTA.
- **00:17** Add an accent color. Keep icons consistent. Remove unnecessary embellishments.
- **00:23** Inner corner radius equals outer corner radius minus padding.
- **00:26** Improve text contrast. Wrap headline text properly. Align by eye, not just by pixel size.
- **00:33** Tabular nums. Add loading states. Animate useful feedback. Follow for more.

### Review notes

**Visible checklist:** Delete filler badges; drop redundant labels; unitalicize random words; mono only where needed; use a design system; show the actual product; enlarge the main feature; group with spacing; make headlines specific; emphasize the CTA; add an accent colour; keep icons consistent; remove embellishments; inner radius = outer − padding; improve text contrast; wrap headlines properly; align by eye, not pixels; use tabular numbers; add loading states; animate useful feedback.

**Visual observations:** Examples progress from hero text and FAQs to feature grids, pricing cards, nested corners, text wrapping and numerical displays. “Unitalicize” is visible on screen; the raw speech recognizer incorrectly produced “italicize”.

**Takeaway:** Improve information hierarchy and consistency before adding ornament. Preserve meaningful labels and status badges.

## V4 — Give this to your AI agent-Follow these animation rules in every UI you build-- Entrances- start.mp4

Duration: approximately 48.43 seconds.

### Edited transcript

- **00:00** Don't scale from 0, scale from 0.97.
- **00:03** Also scale buttons down to 0.97 with a press so it feels more responsive.
- **00:07** When a password’s wrong, don’t just turn it red; shake it too so it’s obvious.
- **00:10** Don't fade between steps and a stepper, slide it in the appropriate direction instead.
- **00:15** Accordions snap because height auto can’t be animated. Add interpolate-size so it opens smoothly.
- **00:21** Animating top or left is slow because the browser repaints every frame. Animate transform
- **00:26** instead to keep it smooth.
- **00:27** Switching themes can fire every transition at once, which can look glitchy, turn off the
- **00:31** transition during the switch.
- **00:33** Waiting for every tooltip can feel slow, only delay the first one and make everyone after
- **00:37** snappy.
- **00:38** A fixed transition can make a flick feel mechanical, use a spring to keep your speed.
- **00:43** If you drag past the end of a carousel, add resistance just like a rubber band.
- **00:47** Follow for more.

### Review notes

**Visible checklist:** Scale from 0.97; press feedback; shake on error; directional slides; smooth height auto; transform, not left; instant theme switch; tooltip skip delay; velocity springs; rubber banding.

**Visual observations:** Dialog entrance and button press appear first; password feedback and forward/back steps follow; the middle shows expanding content, a toast and theme switching; the end shows tooltip timing and gesture physics. CSS/JavaScript snippets demonstrate web implementations.

**Takeaway:** Motion should explain action and continuity. Ufuq uses native SwiftUI equivalents and Reduce Motion alternatives; shaking and blurring remain optional. The transcript preserves the creator’s simplified browser-performance claims rather than endorsing them as universal.

## V5 — Sorry the text contrast is bad 😭 btw some design law definitions-- Squash & stretch- things squ.mp4

Duration: approximately 31.5 seconds.

### Edited transcript

- **00:00** Squash and stretch, anticipation wind-up, staging the focus, pose to pose,
- **00:05** follow through, slow in, slow out, moving in arcs, secondary action, snappy timing,
- **00:12** exaggerated feedback, solid drawing in 3D, overall appeal, Fitts’s law, bigger hit areas,
- **00:20** Hick’s law, Miller’s law, Doherty threshold, Postel’s law, Jakob’s law, frequency of use.
- **00:26** Comment “motion” and I will send you the skill that teaches Claude to do all of this. [Closing phrase unclear.]

### Review notes

**Visible topics:** Squash/stretch; anticipation; staging; pose to pose; follow-through; slow in/out; arcs; secondary action; snappy timing; exaggerated feedback; solid drawing in 3D; overall appeal; Fitts’s law; bigger hit areas; Hick’s law; Miller’s law; Doherty threshold; Postel’s law; Jakob’s law; frequency of use.

**Visual observations:** Captions explain focus, easing, curves, small supporting flourishes and quick feedback. Around 12 s the caption suggests UI motion under 300 ms; around 19 s it enlarges a hit area; around 21 s it groups a long number; around 23 s it suggests responding within 400 ms; the final comparison reduces motion for frequent actions.

**Takeaway:** Use readable grouping, familiar patterns, generous hit targets and responsive feedback. Named laws and timing numbers are heuristics, not measured requirements for Ufuq. The final request to comment for a skill is promotional.

## V6 — The impeccable skill is goated#ai #vibecoding #webdevelopment #softwaredevelopment.mp4

Duration: approximately 34.6 seconds.

### Edited transcript

- **00:00** Get rid of the purple gradient, swap emojis for real icons,
- **00:03** change the tab title and favicon, fewer cards, more space,
- **00:06** Use a font that isn’t Inter, one accent color,
- **00:09** stick to a spacing scale, one corner radius everywhere,
- **00:12** rewrite the copy yourself, use real photos,
- **00:15** get your own domain, design your empty states,
- **00:18** design proper loading states, customize your 404
- **00:21** and error pages, write real and informative error messages,
- **00:24** add animations that mean something,
- **00:26** give AI a reference, write a design brief
- **00:28** that AI reads every time, build a design system first,
- **00:32** finally use the impeccable skill.

### Review notes

**Visible checklist:** Remove purple gradients; real icons, not emoji; tab title/favicon; fewer cards, more room; a font other than Inter; one accent colour; spacing scale; consistent corner radius; rewrite copy; real photos; own domain; empty states; loading states; custom 404 pages; informative errors; meaningful animation; AI reference; design brief; design system first; Impeccable skill.

**Visual observations:** Rapid before/after examples compare inconsistent spacing and radii, placeholder copy and images, empty/loading/error states and decorative motion. The ending advertises a skill.

**Takeaway:** Establish a coherent system and complete the states users encounter. A blanket font, colour or radius rule conflicts with contextual design: retain Ufuq’s brand, native typography and concentric radius relationships. Domain/favicon/404 advice applies to websites, not a new native-app requirement.

## Original reference links

These are the six original user-supplied links with tracking parameters removed. Their order must not be used to infer the attachment mapping. Earlier public previews associated the Impeccable title with the first link and the design-laws title with the second; the other mappings have not been verified.

- https://www.instagram.com/reel/Df1U3_Hyyzv/
- https://www.instagram.com/reel/DfphRvFBx54/
- https://www.instagram.com/reel/Df2jIVJxcTM/
- https://www.instagram.com/reel/DfcnAJFhAa1/
- https://www.instagram.com/reel/DfGCFq_KBl7/
- https://www.instagram.com/reel/DfxOhZmyLXz/
