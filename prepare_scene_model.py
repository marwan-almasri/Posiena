"""
Inject TFLite Model Metadata + 30-class labels into the Kaggle scene model
so MediaPipe.ImageClassifier can load it.

Reads:  Posiena/Models/image_scene.tflite
Writes: Posiena/Models/image_scene.tflite (in place; backup at .raw_backup)

Built directly against tflite_support.metadata + metadata_schema_py_generated
because the higher-level metadata_writers package isn't published for
macOS arm64 / Python 3.11.

Usage: python3 prepare_scene_model.py
"""
import os
import shutil
import tempfile

import flatbuffers
from tflite_support import metadata as _metadata
from tflite_support import metadata_schema_py_generated as _meta_fb

MODEL_PATH = "Posiena/Models/image_scene.tflite"
BACKUP_PATH = MODEL_PATH + ".raw_backup"

LABELS = [
    "Portrait", "Group Portrait", "Kids", "Dogs", "Cats", "Macro", "Food",
    "Beach", "Mountains", "Waterfall", "Snow", "Landscape", "Underwater",
    "Architecture", "Sunrise/Sunset", "Blue Sky", "Overcast", "Greenery",
    "Autumn Plants", "Flower", "Night", "Stage", "Fireworks",
    "Candle Light", "Neon Lights", "Indoor", "Backlight", "Text",
    "QR Code", "Monitor Screen",
]

# 1. Backup the raw model so re-runs are idempotent
if not os.path.exists(BACKUP_PATH):
    shutil.copy2(MODEL_PATH, BACKUP_PATH)
    print(f"Backed up raw model -> {BACKUP_PATH}")
shutil.copy2(BACKUP_PATH, MODEL_PATH)  # always start from the raw

# 2. Build ModelMetadata
model_meta = _meta_fb.ModelMetadataT()
model_meta.name = "Image Scene Classifier"
model_meta.description = "30-class camera scene classifier (Mobile AI 2021)."
model_meta.version = "v1"
model_meta.author = "sayannath235 (Kaggle)"
model_meta.license = "Apache 2.0"

# Input: 224x224x3 RGB, raw 0-255 float32
input_meta = _meta_fb.TensorMetadataT()
input_meta.name = "image"
input_meta.description = "Input image, 224x224 RGB, float32 in [0, 255]."
input_meta.content = _meta_fb.ContentT()
input_meta.content.contentProperties = _meta_fb.ImagePropertiesT()
input_meta.content.contentProperties.colorSpace = _meta_fb.ColorSpaceType.RGB
input_meta.content.contentPropertiesType = (
    _meta_fb.ContentProperties.ImageProperties
)

norm = _meta_fb.ProcessUnitT()
norm.optionsType = _meta_fb.ProcessUnitOptions.NormalizationOptions
norm.options = _meta_fb.NormalizationOptionsT()
norm.options.mean = [0.0]
norm.options.std = [1.0]
input_meta.processUnits = [norm]

stats_in = _meta_fb.StatsT()
stats_in.max = [255.0]
stats_in.min = [0.0]
input_meta.stats = stats_in

# Output: 1x30 probabilities
output_meta = _meta_fb.TensorMetadataT()
output_meta.name = "probability"
output_meta.description = "Probabilities for each of the 30 scene classes."
output_meta.content = _meta_fb.ContentT()
output_meta.content.contentProperties = _meta_fb.FeaturePropertiesT()
output_meta.content.contentPropertiesType = (
    _meta_fb.ContentProperties.FeatureProperties
)

stats_out = _meta_fb.StatsT()
stats_out.max = [1.0]
stats_out.min = [0.0]
output_meta.stats = stats_out

labels_assoc = _meta_fb.AssociatedFileT()
labels_assoc.name = "labels.txt"
labels_assoc.description = "Labels for scene classes."
labels_assoc.type = _meta_fb.AssociatedFileType.TENSOR_AXIS_LABELS
output_meta.associatedFiles = [labels_assoc]

# Wrap in subgraph
subgraph = _meta_fb.SubGraphMetadataT()
subgraph.inputTensorMetadata = [input_meta]
subgraph.outputTensorMetadata = [output_meta]
model_meta.subgraphMetadata = [subgraph]

# 3. Serialize ModelMetadata to flatbuffer bytes
builder = flatbuffers.Builder(0)
builder.Finish(
    model_meta.Pack(builder),
    _metadata.MetadataPopulator.METADATA_FILE_IDENTIFIER,
)
metadata_buf = builder.Output()

# 4. Write labels.txt to a temp file for the populator to attach
labels_dir = tempfile.mkdtemp()
labels_path = os.path.join(labels_dir, "labels.txt")
with open(labels_path, "w") as f:
    f.write("\n".join(LABELS))

# 5. Populate
populator = _metadata.MetadataPopulator.with_model_file(MODEL_PATH)
populator.load_metadata_buffer(metadata_buf)
populator.load_associated_files([labels_path])
populator.populate()
print(f"Populated {MODEL_PATH} with metadata + {len(LABELS)} labels")

# 6. Verify
disp = _metadata.MetadataDisplayer.with_model_file(MODEL_PATH)
print("\n--- Metadata summary ---")
print(disp.get_metadata_json()[:500] + " ...")
print("Associated files:", disp.get_packed_associated_file_list())
