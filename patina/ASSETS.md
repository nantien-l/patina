# PATINA Assets Naming Convention

To maintain consistency across the project, please follow these naming rules for all violin image assets. All images should be exported as PNG or HEIC with transparency where applicable.

## Naming Pattern
`violin_{codename}_{layer}`

- `violin`: Prefix for all violin assets.
- `{codename}`: The internal code name of the violin (in lowercase, e.g., `dawn`, `ember`, `whisper`).
- `{layer}`: The specific layer of the violin image.

## Layer Definitions

| Layer | Naming Suffix | Description |
| :--- | :--- | :--- |
| **Body Mask** | `_bodyMask` | A grayscale mask defining the shape of the violin body. Used for clipping and blending. |
| **Back Texture** | `_back` | The wood grain texture of the back plate. |
| **Varnish** | `_varnish` | The glossy or matte finish layer, including highlights and wear patterns. |

## Example Assets
For "The Dawn" (codename: `dawn`):
- `violin_dawn_bodyMask`
- `violin_dawn_back`
- `violin_dawn_varnish`

For "The Ember" (codename: `ember`):
- `violin_ember_bodyMask`
- `violin_ember_back`
- `violin_ember_varnish`

For "The Whisper" (codename: `whisper`):
- `violin_whisper_bodyMask`
- `violin_whisper_back`
- `violin_whisper_varnish`

