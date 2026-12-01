shader_type canvas_item;

// Ползунок от 0.0 (цветной) до 1.0 (полностью ч/б)
uniform float grayscale : hint_range(0.0, 1.0) = 1.0;

void fragment() {
    vec4 tex_color = texture(TEXTURE, UV);
    // Стандартная формула перевода в оттенки серого с учетом восприятия глазом
    float gray = dot(tex_color.rgb, vec3(0.299, 0.587, 0.114));
    // Плавное смешивание между оригиналом и ч/б
    vec3 final_color = mix(tex_color.rgb, vec3(gray), grayscale);
    COLOR = vec4(final_color, tex_color.a);
}