<?php

namespace App\Http\Requests\HomeModels;

use Illuminate\Contracts\Validation\ValidationRule;
use Illuminate\Foundation\Http\FormRequest;

class UpdateHomeModelRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()->can('update', $this->route('model'));
    }

    /**
     * @return array<string, ValidationRule|array<mixed>|string>
     */
    public function rules(): array
    {
        return [
            'name' => ['required', 'string', 'max:255'],
            'description' => ['nullable', 'string', 'max:5000'],
            'bedrooms' => ['nullable', 'integer', 'min:0', 'max:100'],
            'area_sqm' => ['nullable', 'numeric', 'min:0', 'max:99999999'],
            'scale_note' => ['nullable', 'string', 'max:255'],
        ];
    }
}
