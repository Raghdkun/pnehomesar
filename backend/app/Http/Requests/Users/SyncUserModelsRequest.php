<?php

namespace App\Http\Requests\Users;

use App\Models\HomeModel;
use Illuminate\Contracts\Validation\ValidationRule;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class SyncUserModelsRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()->can('assignModels', $this->route('user'));
    }

    /**
     * @return array<string, ValidationRule|array<mixed>|string>
     */
    public function rules(): array
    {
        return [
            'home_model_ids' => ['present', 'array'],
            'home_model_ids.*' => ['integer', 'distinct', Rule::exists(HomeModel::class, 'id')->withoutTrashed()],
        ];
    }
}
