{{-- Link preview (WhatsApp, Telegram, Facebook, …). Pages override $share: title, description, image. --}}
@php
    $share = [
        'title' => 'Main bola bareng, tinggal gabung ⚽',
        'description' => 'Cari jadwal futsal, mini soccer & sepak bola di sekitarmu. Pilih posisi, bayar, langsung main. Tanpa bikin akun!',
        'image' => asset('images/og.jpg'),
        ...($share ?? []),
    ];
@endphp
<meta name="description" content="{{ $share['description'] }}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="{{ config('app.name') }}">
<meta property="og:locale" content="id_ID">
<meta property="og:url" content="{{ url()->current() }}">
<meta property="og:title" content="{{ $share['title'] }}">
<meta property="og:description" content="{{ $share['description'] }}">
<meta property="og:image" content="{{ $share['image'] }}">
<meta name="twitter:card" content="summary_large_image">
