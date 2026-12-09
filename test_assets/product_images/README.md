# Product images for the automated "retail chain" scenario

Put **AI-generated product photos** in this folder. The scenario test (`integration_test/suites/scenario_suite.dart`)
creates 20 products and gives each one the image whose file name starts with its two-digit number:

| File name must start with | Product |
|---|---|
| `01_` | Classic Oxford Shirt |
| `02_` | Linen Summer Shirt |
| `03_` | Slim Fit Chinos |
| `04_` | Indigo Denim Jeans |
| `05_` | Merino Wool Sweater |
| `06_` | Cashmere Scarf |
| `07_` | Silk Wrap Dress |
| `08_` | Floral Midi Dress |
| `09_` | Cotton Kurta |
| `10_` | Embroidered Nehru Jacket |
| `11_` | Leather Belt |
| `12_` | Canvas Sneakers |
| `13_` | Leather Derby Shoes |
| `14_` | Athleisure Track Jacket |
| `15_` | Wool Blend Blazer |
| `16_` | Silk Tie |
| `17_` | Leather Tote Bag |
| `18_` | Aviator Sunglasses |
| `19_` | Cotton Boxer Pack |
| `20_` | Wool Overcoat |

Examples: `01_classic_oxford_shirt.png`, `07_silk_wrap_dress.jpg`.

* Formats: PNG, JPG/JPEG or WEBP, **10 MB or less** each (the app rejects bigger files). About 1024 x 1024 is plenty.
* Use the prompts in `PROMPTS.md` (one per product) with any image generator.
* If a product's image is missing the test still runs: that product is created without a picture and the report says how many images were found and uploaded.
* The files stay on your PC; the test uploads them to the *test* Supabase project's `product-media` storage bucket.
