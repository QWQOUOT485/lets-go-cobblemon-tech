package com.cobblemonridingfix.mixin;

import com.cobblemon.mod.common.api.riding.RidingProperties;
import com.cobblemon.mod.common.api.riding.RidingStyle;
import com.cobblemon.mod.common.api.riding.behaviour.RidingBehaviourSettings;
import java.util.List;
import java.util.Map;
import net.minecraft.class_9129;
import org.spongepowered.asm.mixin.Final;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Mutable;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

/**
 * Normalizes empty RidingProperties#behaviours maps ({}) to null.
 *
 * Cobblemon 1.8.4 expects non-rideable forms to have behaviours == null, not an empty Map.
 * Datapacks that define `"riding": { "behaviours": {} }` (e.g. Greninja Bond/Ash/Mega, Floette Ange)
 * otherwise crash StatWidget#getRideBehaviourIndex with:
 *   IllegalArgumentException: Cannot coerce value to an empty range: maximum -1 is less than minimum 0.
 * and also trigger ArithmeticException (/ by zero) in StatWidget#mouseClicked and
 * IndexOutOfBoundsException in Pokedex StatsWidget.
 */
@Mixin(value = RidingProperties.class, remap = false)
public abstract class RidingPropertiesMixin {
    @Shadow
    @Final
    @Mutable
    private Map<RidingStyle, RidingBehaviourSettings> behaviours;

    @Inject(method = "<init>(Ljava/util/List;Ljava/util/List;Ljava/util/Map;)V", at = @At("TAIL"), remap = false)
    private void cobblemonRidingFix$sanitizeAfterInit(
            List<?> seats,
            List<?> conditions,
            Map<?, ?> behaviours,
            CallbackInfo ci
    ) {
        if (this.behaviours != null && this.behaviours.isEmpty()) {
            this.behaviours = null;
        }
    }

    @Inject(method = "getBehaviours()Ljava/util/Map;", at = @At("RETURN"), cancellable = true, remap = false)
    private void cobblemonRidingFix$normalizeEmptyBehaviours(
            CallbackInfoReturnable<Map<RidingStyle, RidingBehaviourSettings>> cir
    ) {
        Map<RidingStyle, RidingBehaviourSettings> value = cir.getReturnValue();
        if (value != null && value.isEmpty()) {
            this.behaviours = null;
            cir.setReturnValue(null);
        }
    }

    @Inject(method = "encode(Lnet/minecraft/class_9129;)V", at = @At("HEAD"), remap = false)
    private void cobblemonRidingFix$sanitizeBeforeEncode(class_9129 buffer, CallbackInfo ci) {
        if (this.behaviours != null && this.behaviours.isEmpty()) {
            this.behaviours = null;
        }
    }
}
