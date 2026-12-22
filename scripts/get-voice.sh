#!/bin/zsh
# Gets Perch its natural voice for calls: Kokoro, a neural voice that runs on this Mac.
#
# Perch itself never downloads anything. This script does, when you run it: about 140 MB of
# model files from Hugging Face (FluidInference/kokoro-82m-coreml, at a fixed revision), put
# where Perch looks for them. Without them Perch speaks with the system's voice.
#
# It comes with one voice, Heart. --voices adds the other 27 English ones (74 MB to download,
# 14 MB kept once Perch has converted them); you pick one in Perch's settings, under More.
#
#   scripts/get-voice.sh            download what is missing
#   scripts/get-voice.sh --voices   the same, and the other voices too
#   scripts/get-voice.sh --check    only see whether every file can be reached
#   scripts/get-voice.sh --remove   delete the voice again
set -e

REPO=https://huggingface.co/FluidInference/kokoro-82m-coreml/resolve/2a6fab11d9a58509115c37b56a82a1b3357893b9
MODELS=$HOME/.cache/fluidaudio/Models

case ${1:-} in
  --remove)
    rm -rf $MODELS/kokoro-82m-coreml $MODELS/kokoro
    echo "Removed. Perch speaks with the system's voice again."
    exit 0 ;;
  --check|--voices|"") ;;
  *) echo "unknown argument: $1" >&2; exit 64 ;;
esac

# Each line: where the file is in the repository, then where it goes under $MODELS.
FILES=(
  "ANE/KokoroAlbert.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroAlbert.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroAlbert.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroAlbert.mlmodelc/coremldata.bin"
  "ANE/KokoroAlbert.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroAlbert.mlmodelc/metadata.json"
  "ANE/KokoroAlbert.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroAlbert.mlmodelc/model.mil"
  "ANE/KokoroAlbert.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroAlbert.mlmodelc/weights/weight.bin"
  "ANE/KokoroAlignment.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroAlignment.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroAlignment.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroAlignment.mlmodelc/coremldata.bin"
  "ANE/KokoroAlignment.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroAlignment.mlmodelc/metadata.json"
  "ANE/KokoroAlignment.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroAlignment.mlmodelc/model.mil"
  "ANE/KokoroAlignment.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroAlignment.mlmodelc/weights/weight.bin"
  "ANE/KokoroNoise_v2.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroNoise_v2.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroNoise_v2.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroNoise_v2.mlmodelc/coremldata.bin"
  "ANE/KokoroNoise_v2.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroNoise_v2.mlmodelc/metadata.json"
  "ANE/KokoroNoise_v2.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroNoise_v2.mlmodelc/model.mil"
  "ANE/KokoroNoise_v2.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroNoise_v2.mlmodelc/weights/weight.bin"
  "ANE/KokoroPostAlbert.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroPostAlbert.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroPostAlbert.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroPostAlbert.mlmodelc/coremldata.bin"
  "ANE/KokoroPostAlbert.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroPostAlbert.mlmodelc/metadata.json"
  "ANE/KokoroPostAlbert.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroPostAlbert.mlmodelc/model.mil"
  "ANE/KokoroPostAlbert.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroPostAlbert.mlmodelc/weights/weight.bin"
  "ANE/KokoroProsody_v2.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroProsody_v2.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroProsody_v2.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroProsody_v2.mlmodelc/coremldata.bin"
  "ANE/KokoroProsody_v2.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroProsody_v2.mlmodelc/model.mil"
  "ANE/KokoroProsody_v2.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroProsody_v2.mlmodelc/weights/weight.bin"
  "ANE/KokoroTail_v2.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroTail_v2.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroTail_v2.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroTail_v2.mlmodelc/coremldata.bin"
  "ANE/KokoroTail_v2.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroTail_v2.mlmodelc/metadata.json"
  "ANE/KokoroTail_v2.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroTail_v2.mlmodelc/model.mil"
  "ANE/KokoroTail_v2.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroTail_v2.mlmodelc/weights/weight.bin"
  "ANE/KokoroVocoder.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroVocoder.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroVocoder.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroVocoder.mlmodelc/coremldata.bin"
  "ANE/KokoroVocoder.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroVocoder.mlmodelc/metadata.json"
  "ANE/KokoroVocoder.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroVocoder.mlmodelc/model.mil"
  "ANE/KokoroVocoder.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroVocoder.mlmodelc/weights/weight.bin"
  "ANE/KokoroVocoder_v2.mlmodelc/analytics/coremldata.bin kokoro-82m-coreml/ANE/KokoroVocoder_v2.mlmodelc/analytics/coremldata.bin"
  "ANE/KokoroVocoder_v2.mlmodelc/coremldata.bin kokoro-82m-coreml/ANE/KokoroVocoder_v2.mlmodelc/coremldata.bin"
  "ANE/KokoroVocoder_v2.mlmodelc/metadata.json kokoro-82m-coreml/ANE/KokoroVocoder_v2.mlmodelc/metadata.json"
  "ANE/KokoroVocoder_v2.mlmodelc/model.mil kokoro-82m-coreml/ANE/KokoroVocoder_v2.mlmodelc/model.mil"
  "ANE/KokoroVocoder_v2.mlmodelc/weights/weight.bin kokoro-82m-coreml/ANE/KokoroVocoder_v2.mlmodelc/weights/weight.bin"
  "ANE/af_heart.bin kokoro-82m-coreml/ANE/af_heart.bin"
  "ANE/vocab.json kokoro-82m-coreml/ANE/vocab.json"
  "G2PDecoder.mlmodelc/analytics/coremldata.bin kokoro/G2PDecoder.mlmodelc/analytics/coremldata.bin"
  "G2PDecoder.mlmodelc/coremldata.bin kokoro/G2PDecoder.mlmodelc/coremldata.bin"
  "G2PDecoder.mlmodelc/metadata.json kokoro/G2PDecoder.mlmodelc/metadata.json"
  "G2PDecoder.mlmodelc/model.mil kokoro/G2PDecoder.mlmodelc/model.mil"
  "G2PDecoder.mlmodelc/weights/weight.bin kokoro/G2PDecoder.mlmodelc/weights/weight.bin"
  "G2PEncoder.mlmodelc/analytics/coremldata.bin kokoro/G2PEncoder.mlmodelc/analytics/coremldata.bin"
  "G2PEncoder.mlmodelc/coremldata.bin kokoro/G2PEncoder.mlmodelc/coremldata.bin"
  "G2PEncoder.mlmodelc/metadata.json kokoro/G2PEncoder.mlmodelc/metadata.json"
  "G2PEncoder.mlmodelc/model.mil kokoro/G2PEncoder.mlmodelc/model.mil"
  "G2PEncoder.mlmodelc/weights/weight.bin kokoro/G2PEncoder.mlmodelc/weights/weight.bin"
  "g2p_vocab.json kokoro/g2p_vocab.json"
  "us_lexicon_cache.json kokoro/us_lexicon_cache.json"
)

# The other voices, as the repository has them: Perch turns each into the form the model reads.
VOICES=(af_alloy af_aoede af_bella af_jessica af_kore af_nicole af_nova af_river af_sarah af_sky
  am_adam am_echo am_eric am_fenrir am_liam am_michael am_onyx am_puck am_santa
  bf_alice bf_emma bf_isabella bf_lily bm_daniel bm_fable bm_george bm_lewis)
if [[ ${1:-} == --check || ${1:-} == --voices ]]; then
  for voice in $VOICES; do
    # Not one Perch has converted already.
    [[ $1 == --voices && -s $MODELS/kokoro-82m-coreml/ANE/$voice.bin ]] && continue
    FILES+=("voices/$voice.json kokoro-82m-coreml/ANE/voices/$voice.json")
  done
fi

count=0
for line in $FILES; do
  from=${line%% *} to=$MODELS/${line##* }
  if [[ ${1:-} == --check ]]; then
    code=$(curl -s -o /dev/null -w '%{http_code}' -I -L "$REPO/$from")
    [[ $code == 200 ]] || { echo "can't reach $from ($code)" >&2; exit 1; }
  elif [[ ! -s $to ]]; then
    mkdir -p ${to:h}
    # To a temporary name first, so a download that stops halfway isn't taken for the file.
    curl -fsSL --retry 3 -o $to.part "$REPO/$from"
    mv $to.part $to
    count=$((count + 1))
  fi
done

if [[ ${1:-} == --check ]]; then
  echo "All ${#FILES} files can be reached."
else
  echo "Downloaded $count of ${#FILES} files to $MODELS."
  echo "Perch uses the voice from its next call. The first call after this takes a while to load it."
  [[ ${1:-} == --voices ]] && echo "Choose a voice in Perch's settings, under More."
  true
fi
