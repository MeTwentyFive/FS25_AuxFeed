"""Build the Farming Simulator 25 mod ZIP under dist/."""

from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


def main():
    source = Path(__file__).resolve().parent
    archive = source / "dist" / "FS25_AuxFeed.zip"
    files = ("README.txt", "icon_AuxFeed.dds", "modDesc.xml", "scripts/DailyFeeder.lua")
    archive.parent.mkdir(exist_ok=True)

    with ZipFile(archive, "w", compression=ZIP_DEFLATED) as mod_zip:
        for filename in files:
            mod_zip.write(source / filename, filename)

    print(archive)


if __name__ == "__main__":
    main()
