<?php

namespace App\Http\Requests\Uploads;

use App\Models\HomeModel;
use App\Models\UploadSession;
use App\Support\Bytes;
use Illuminate\Contracts\Validation\ValidationRule;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

class StartUploadRequest extends FormRequest
{
    public function authorize(): bool
    {
        $replacing = $this->replacing();

        return $this->user()->can('create', UploadSession::class)
            && ($replacing === null || $this->user()->can('update', $replacing));
    }

    /**
     * @return array<string, ValidationRule|array<mixed>|string>
     */
    public function rules(): array
    {
        return [
            'filename' => ['required', 'string', 'max:255', 'regex:/\.glb$/i'],
            'name' => ['nullable', 'string', 'max:255'],
            'total_size' => ['required', 'integer', 'min:20', 'max:'.config('uploads.max_size')],
            'chunk_size' => ['required', 'integer', 'min:'.config('uploads.min_chunk_size'), 'max:'.config('uploads.max_chunk_size')],
            'chunk_count' => ['required', 'integer', 'min:1'],
            'checksum_sha256' => ['required', 'string', 'regex:/^[a-f0-9]{64}$/'],
            'home_model_id' => ['nullable', 'integer', Rule::exists(HomeModel::class, 'id')->withoutTrashed()],
        ];
    }

    /**
     * @return array<string, string>
     */
    public function messages(): array
    {
        return [
            'filename.regex' => 'Only .glb files can be uploaded.',
            'total_size.max' => 'The file is larger than the '.Bytes::format((int) config('uploads.max_size')).' limit.',
            'total_size.min' => 'The file is too small to be a GLB.',
        ];
    }

    /**
     * @return array<int, callable(Validator): void>
     */
    public function after(): array
    {
        return [
            function (Validator $validator): void {
                if ($validator->errors()->isNotEmpty()) {
                    return;
                }

                $expected = (int) ceil($this->integer('total_size') / $this->integer('chunk_size'));

                if ($this->integer('chunk_count') !== $expected) {
                    $validator->errors()->add('chunk_count', "The chunk count must be {$expected} for this size and chunk size.");
                }
            },
        ];
    }

    public function replacing(): ?HomeModel
    {
        $id = $this->input('home_model_id');

        return is_numeric($id) ? HomeModel::query()->find((int) $id) : null;
    }
}
