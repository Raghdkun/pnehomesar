import type { SVGAttributes } from 'react';

// A house drawn as a wireframe box: the product in one glyph.
export default function AppLogoIcon(props: SVGAttributes<SVGElement>) {
    return (
        <svg {...props} viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
            <path
                fillRule="evenodd"
                clipRule="evenodd"
                d="M12 2.6 2.5 10v11.4h19V10L12 2.6Zm0 2.54 7.5 5.84v8.42h-4.25v-6.9h-6.5v6.9H4.5v-8.42L12 5.14Zm-1.25 9.36v4.9h2.5v-4.9h-2.5Z"
            />
        </svg>
    );
}
