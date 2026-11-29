<?php

use Database\Seeders\Support\MinimalGlb;

it('builds a structurally valid GLB', function () {
    $glb = MinimalGlb::box();

    $header = unpack('a4magic/Vversion/Vlength', $glb);

    expect($header['magic'])->toBe('glTF')
        ->and($header['version'])->toBe(2)
        ->and($header['length'])->toBe(strlen($glb))
        ->and(strlen($glb) % 4)->toBe(0);

    $jsonChunk = unpack('Vlength/a4type', $glb, 12);
    $json = json_decode(substr($glb, 20, $jsonChunk['length']), true, flags: JSON_THROW_ON_ERROR);

    expect($jsonChunk['type'])->toBe('JSON')
        ->and($json['asset']['version'])->toBe('2.0')
        ->and($json['accessors'][0]['count'])->toBe(24)
        ->and($json['meshes'][0]['primitives'][0]['attributes'])->toHaveKeys(['POSITION', 'NORMAL']);

    $binChunk = unpack('Vlength/a4type', $glb, 20 + $jsonChunk['length']);

    expect($binChunk['type'])->toBe("BIN\0")
        ->and($binChunk['length'])->toBeGreaterThanOrEqual($json['buffers'][0]['byteLength']);
});

it('sizes the box in metres', function () {
    $glb = MinimalGlb::box(width: 12, height: 4, depth: 6);
    $json = json_decode(substr($glb, 20, unpack('V', $glb, 12)[1]), true);

    expect($json['accessors'][0]['max'])->toEqual([6.0, 4.0, 3.0])
        ->and($json['accessors'][0]['min'])->toEqual([-6.0, 0.0, -3.0]);
});
