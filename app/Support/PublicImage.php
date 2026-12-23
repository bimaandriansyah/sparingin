<?php

namespace App\Support;

use Illuminate\Http\UploadedFile;
use Illuminate\Support\Str;

/**
 * Stores an uploaded image on the public disk after re-encoding it with GD.
 * Re-encoding drops EXIF/metadata (GPS location, phone model, …) that phone photos carry,
 * which matters because these files are publicly reachable.
 */
class PublicImage
{
    /** Longest side in px. Keeps pages light and link previews small enough for WhatsApp (max ±600 KB). */
    private const MAX_SIDE = 1280;

    /** @param  bool  $photo  always save as JPEG (posters: no transparency needed, PNG would be too heavy) */
    public static function store(UploadedFile $file, string $dir, bool $photo = false): string
    {
        $image = @imagecreatefromstring((string) file_get_contents($file->getRealPath()));
        if ($image === false) {
            return $file->store($dir, 'public'); // not decodable by GD; validation already ensured it's an image
        }

        $scale = self::MAX_SIDE / max(imagesx($image), imagesy($image));
        if ($scale < 1) {
            imagealphablending($image, false);
            $image = imagescale($image, max(1, (int) round(imagesx($image) * $scale)), max(1, (int) round(imagesy($image) * $scale)));
        }

        $png = ! $photo && $file->getMimeType() === 'image/png'; // keep PNG for transparency (logos)
        $path = $dir.'/'.Str::random(40).($png ? '.png' : '.jpg');

        ob_start();
        if ($png) {
            imagesavealpha($image, true);
            imagepng($image, null, 6);
        } else {
            // Flatten on white, otherwise transparent areas turn black
            $flat = imagecreatetruecolor(imagesx($image), imagesy($image));
            imagefill($flat, 0, 0, imagecolorallocate($flat, 255, 255, 255));
            imagecopy($flat, $image, 0, 0, 0, 0, imagesx($image), imagesy($image));
            imagejpeg($flat, null, 82);
        }
        \Illuminate\Support\Facades\Storage::disk('public')->put($path, ob_get_clean());
        imagedestroy($image);

        return $path;
    }
}
