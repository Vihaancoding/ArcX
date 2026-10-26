using System.Numerics;
using Microsoft.UI.Composition;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Hosting;
using Microsoft.UI.Xaml.Media.Animation;

namespace ArcX.Themes;

/// <summary>Short, system-like motion, mirroring DS.Motion on macOS. Nothing loops and nothing
/// runs while idle. SwiftUI springs are expressed as Composition natural-motion springs: the
/// SwiftUI "response" is the undamped period, Composition's Period is response / 2π.</summary>
public static class Motion
{
    public static readonly TimeSpan Hover = TimeSpan.FromMilliseconds(120);
    public static readonly TimeSpan Quick = TimeSpan.FromMilliseconds(160);

    public readonly record struct Spring(double Response, float Damping)
    {
        public TimeSpan Period => TimeSpan.FromSeconds(Response / (2 * Math.PI));
    }

    public static readonly Spring Standard = new(0.28, 0.88f);
    public static readonly Spring Space = new(0.32, 0.90f);
    public static readonly Spring Surface = new(0.26, 0.86f);

    public static EasingFunctionBase EaseOut() => new CubicEase { EasingMode = EasingMode.EaseOut };

    /// <summary>Springs a UIElement's Composition translation (needs no layout pass).</summary>
    public static void SpringTranslation(UIElement element, Vector3 to, Spring spring)
    {
        ElementCompositionPreview.SetIsTranslationEnabled(element, true);
        var visual = ElementCompositionPreview.GetElementVisual(element);
        var animation = visual.Compositor.CreateSpringVector3Animation();
        animation.FinalValue = to;
        animation.DampingRatio = spring.Damping;
        animation.Period = spring.Period;
        visual.StartAnimation("Translation", animation);
    }

    /// <summary>Sets the translation immediately (used while a gesture is tracking the finger).</summary>
    public static void SetTranslation(UIElement element, Vector3 value)
    {
        ElementCompositionPreview.SetIsTranslationEnabled(element, true);
        var visual = ElementCompositionPreview.GetElementVisual(element);
        visual.StopAnimation("Translation");
        visual.Properties.InsertVector3("Translation", value);
    }

    /// <summary>Slide-and-fade entrance used when the sidebar changes space.</summary>
    public static void SlideIn(UIElement element, float fromX)
    {
        ElementCompositionPreview.SetIsTranslationEnabled(element, true);
        var visual = ElementCompositionPreview.GetElementVisual(element);
        var compositor = visual.Compositor;
        visual.Properties.InsertVector3("Translation", new Vector3(fromX, 0, 0));
        SpringTranslation(element, Vector3.Zero, Space);

        var fade = compositor.CreateScalarKeyFrameAnimation();
        fade.InsertKeyFrame(0f, 0.4f);
        fade.InsertKeyFrame(1f, 1f, compositor.CreateCubicBezierEasingFunction(new Vector2(0.2f, 0.8f), new Vector2(0.3f, 1f)));
        fade.Duration = Quick;
        visual.StartAnimation("Opacity", fade);
    }

    /// <summary>Fade + scale-in for floating surfaces (command bar, find bar).</summary>
    public static void PopIn(UIElement element)
    {
        var visual = ElementCompositionPreview.GetElementVisual(element);
        var compositor = visual.Compositor;
        if (element is FrameworkElement fe)
            visual.CenterPoint = new Vector3((float)fe.ActualWidth / 2, 0, 0);
        var ease = compositor.CreateCubicBezierEasingFunction(new Vector2(0.2f, 0.8f), new Vector2(0.3f, 1f));

        var scale = compositor.CreateVector3KeyFrameAnimation();
        scale.InsertKeyFrame(0f, new Vector3(0.97f, 0.97f, 1f));
        scale.InsertKeyFrame(1f, Vector3.One, ease);
        scale.Duration = Quick;

        var fade = compositor.CreateScalarKeyFrameAnimation();
        fade.InsertKeyFrame(0f, 0f);
        fade.InsertKeyFrame(1f, 1f, ease);
        fade.Duration = Quick;

        visual.StartAnimation("Scale", scale);
        visual.StartAnimation("Opacity", fade);
    }
}
