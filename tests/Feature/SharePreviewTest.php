<?php

namespace Tests\Feature;

use App\Models\Event;
use App\Support\PublicImage;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class SharePreviewTest extends TestCase
{
    use RefreshDatabase;

    public function test_home_and_community_have_a_link_preview(): void
    {
        $this->get('/')->assertOk()
            ->assertSee('property="og:title" content="Main bola bareng, tinggal gabung ⚽"', false)
            ->assertSee('property="og:image" content="'.asset('images/og.jpg').'"', false);
        $this->assertFileExists(public_path('images/og.jpg'));

        $community = Event::factory()->create()->community;
        $this->get(route('community.public', $community))->assertOk()->assertSee('content="Jadwal main '.e($community->name).' ⚽"', false);
        $this->get('/login')->assertOk()->assertSee('og:image', false);
    }

    public function test_event_preview_shows_details_and_escapes_the_title(): void
    {
        $event = Event::factory()->create(['title' => 'Fun "Game" <b>', 'sport' => 'futsal', 'location' => 'GOR Senayan', 'starts_at' => now()->addWeek()->setTime(19, 30)]);
        $event->rebuildTeams([['name' => 'A', 'formation' => '1-2-1']], 50000, 50000);

        $this->get(route('event.public', $event))->assertOk()
            ->assertSee('content="Fun &quot;Game&quot; &lt;b&gt; ⚽ Futsal"', false)
            ->assertSee('19:30 WIB · GOR Senayan · Iuran Rp50K', false)
            ->assertSee(asset('images/og.jpg'), false);

        $event->update(['poster_path' => 'posters/x.jpg']);
        $this->get(route('event.join', $event))->assertOk()->assertSee('property="og:image" content="'.asset('storage/posters/x.jpg').'"', false);
    }

    public function test_posters_are_shrunk_to_jpeg_and_logos_keep_png(): void
    {
        Storage::fake('public');
        $poster = PublicImage::store(UploadedFile::fake()->image('p.png', 3000, 1500), 'posters', photo: true);
        $this->assertStringEndsWith('.jpg', $poster);
        $this->assertSame([1280, 640], array_slice(getimagesize(Storage::disk('public')->path($poster)), 0, 2));

        $logo = PublicImage::store(UploadedFile::fake()->image('l.png', 200, 100), 'logos');
        $this->assertStringEndsWith('.png', $logo);
        $this->assertSame([200, 100], array_slice(getimagesize(Storage::disk('public')->path($logo)), 0, 2));
    }
}
