/* MG GOLF opening scene (from the opening-screen design handoff): pond, fountain, ripples, birds, drifting clouds.
   Sets globalThis.MGGolfMotion = { render, cover }. Same renderer as the iPhone port. */
(() => {
  const span = 1600;
  const depth = 1000;
  const tau = Math.PI * 2;
  const wrap = (value, range) => ((value % range) + range) % range;
  const seeded = n => {
    const x = Math.sin((n + 1) * 127.1) * 43758.5453;
    return x - Math.floor(x);
  };
  const clouds = [
    { offset: .02, altitude: .07, size: .46, opacity: .68 },
    { offset: .33, altitude: .135, size: .30, opacity: .42 },
    { offset: .62, altitude: .045, size: .52, opacity: .61 },
    { offset: .86, altitude: .19, size: .28, opacity: .38 }
  ];
  const birds = [
    { left:false, phase:.17, flutter:.55, altitude:.26, period:15, size:1.06 },
    { left:true, phase:.49, flutter:.22, altitude:.33, period:23, size:.66 },
    { left:false, phase:.78, flutter:.06, altitude:.39, period:32, size:.37 }
  ];
  const fountain = { x:1016, y:654 };
  // The inner jet stays full. Looser droplets leave it at different speeds and heights.
  const water = Array.from({length:850},(_,i) => {
    const inner = i<375;
    const seed = i*7;
    const sweep = 2*seeded(seed+1)-1;
    return {
      phase: seeded(seed),
      life: 1.45+seeded(seed+2)*(inner ? .47 : .79),
      height: (inner ? 144 : 96)+seeded(seed+3)*(inner ? 42 : 102),
      spread: sweep*(inner ? 18+13*seeded(seed+4) : 58+73*seeded(seed+4)),
      nozzle: (2*seeded(seed+5)-1)*(inner ? 6.5 : 4),
      layer: Math.floor(seeded(seed+6)*4)
    };
  });
  const shoreline = [[45,609],[300,608],[660,609],[1110,606],[1485,609],[1512,632],
    [1514,680],[1488,707],[1437,718],[1100,724],[820,721],[600,721],
    [298,719],[251,675],[190,689],[156,716],[43,713],[47,672]];
  const sky = [[170,0],[1450,0],[1390,175],[1340,282],[1310,333],
    [1190,330],[1020,347],[890,340],[690,328],[590,305],[490,280],
    [402,268],[325,266],[260,230],[245,143],[170,143]];

  function cover(width, height, imageWidth, imageHeight) {
    const fit = Math.max(width / imageWidth, height / imageHeight);
    const w = imageWidth * fit, h = imageHeight * fit;
    return { x:(width-w)*.64, y:(height-h)/2, w, h };
  }

  function movingClouds(ctx, cloud, width, height, time) {
    for (const band of clouds) {
      const w = width * band.size, h = w * .27;
      const x = wrap(band.offset + time/25, 1) * width;
      ctx.globalAlpha = band.opacity;
      ctx.drawImage(cloud,x-w/2,height*band.altitude-h*.48,w,h);
      if (x-w/2 < 0) ctx.drawImage(cloud,x+width-w/2,height*band.altitude-h*.48,w,h);
      if (x+w/2 > width) ctx.drawImage(cloud,x-width-w/2,height*band.altitude-h*.48,w,h);
    }
    ctx.globalAlpha = 1;
  }

  function pond(ctx, time) {
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(...shoreline[0]);
    for (const point of shoreline.slice(1)) ctx.lineTo(...point);
    ctx.closePath();
    ctx.clip();
    ctx.fillStyle = 'rgba(0,102,203,.12)';
    ctx.fillRect(0,607,span,119);

    // All rings begin where the fountain meets the water and expand across the surface.
    for (let i=0;i<6;i++) {
      const age = wrap(time/3.6+i/6,1);
      const radius = 7+155*age;
      const opacity = Math.sin(Math.PI*age)*(1-age)*.69;
      ctx.beginPath();
      ctx.ellipse(fountain.x,fountain.y+1,radius,radius*.19,0,0,tau);
      ctx.strokeStyle = 'rgba(162,223,249,'+opacity+')';
      ctx.lineWidth = 2.05-.73*age;
      ctx.stroke();
      ctx.beginPath();
      ctx.ellipse(fountain.x,fountain.y+2.4,radius+2,(radius+2)*.19,0,0,tau);
      ctx.strokeStyle = 'rgba(20,67,98,'+(opacity*.55)+')';
      ctx.lineWidth = 1;
      ctx.stroke();
    }
    ctx.restore();
  }

  function drawFountain(ctx, time) {
    ctx.save();
    ctx.translate(fountain.x,fountain.y);

    // A small, irregular splash patch anchors the fountain to the pond.
    for (let i=0;i<28;i++) {
      const age=wrap(time*.85+seeded(i+8900),1);
      const side=2*seeded(i+8930)-1;
      const front=2*seeded(i+9000)-1;
      ctx.fillStyle='rgba(224,245,255,'+(.23*(1-age))+')';
      ctx.beginPath();
      ctx.ellipse(side*(12+age*45),front*(4+age*7),5+age*8,1+age*1.3,0,0,tau);
      ctx.fill();
    }

    for (let i=0;i<12;i++) {
      const age=wrap(time*2.3+i/12,1);
      ctx.fillStyle='rgba(234,249,255,'+(.25*(1-age))+')';
      ctx.beginPath();
      ctx.ellipse((2*seeded(i+9200)-1)*(3+8*age),-26*age,4+2*age,2.4+2.8*age,0,0,tau);
      ctx.fill();
    }

    // Moving mist fills the narrow core without drawing a solid outline.
    for (let i=0;i<108;i++) {
      const seed=10000+i*5;
      const age=wrap(time/(1.3+seeded(seed+1)*.6)+seeded(seed),1);
      const crest=139+46*seeded(seed+2);
      const spread=(2*seeded(seed+3)-1)*(9+25*seeded(seed+4));
      const x=spread*age+3*age*age;
      const y=-4*crest*age*(1-age);
      const fade=Math.min(1,age*25,(1-age)*24);
      const opacity=fade*(.11+.085*seeded(seed+2));
      ctx.fillStyle='rgba(230,245,251,'+opacity+')';
      ctx.beginPath();
      ctx.ellipse(x,y,3.1+age*3,3.8+Math.abs(.5-age)*5.2,0,0,tau);
      ctx.fill();
    }

    // Independent ballistic paths animate the water without resampling the background.
    const layers = [[],[],[],[]];
    for (const drop of water) {
      const progress = wrap(time/drop.life+drop.phase,1);
      if (progress < .035 || progress > .984) continue;
      const trail = Math.min(.019,progress*.46);
      const back = progress-trail;
      const x = drop.nozzle+drop.spread*progress+5*progress*progress;
      const y = -4*drop.height*progress*(1-progress);
      const px = drop.nozzle+drop.spread*back+5*back*back;
      const py = -4*drop.height*back*(1-back);
      layers[drop.layer].push([px,py,x,y]);
    }
    const weights = [[2.5,.26],[1.95,.43],[1.46,.60],[1.02,.77]];
    for (const [i,streaks] of layers.entries()) {
      const [width,opacity] = weights[i];
      ctx.strokeStyle = 'rgba(234,248,255,'+opacity+')';
      ctx.lineWidth = width;
      ctx.beginPath();
      for (const [fromX,fromY,toX,toY] of streaks) {
        ctx.moveTo(fromX,fromY);
        ctx.lineTo(toX,toY);
      }
      ctx.stroke();
    }
    ctx.restore();
  }

  function flight(ctx, width, height, time) {
    const scale = Math.min(1.25,Math.max(.85,width/950));
    for (const bird of birds) {
      const p = wrap(time/bird.period+bird.phase,1);
      const x = bird.left ? width+30-p*(width+60) : -30+p*(width+60);
      const y = (bird.altitude+.036*Math.sin(p*tau+bird.phase*3))*height;
      const flap = Math.sin(time*(7+bird.flutter*5)+bird.phase*7);
      ctx.save();
      ctx.translate(x,y);
      ctx.scale(scale*bird.size*(bird.left ? -1 : 1),scale*bird.size);
      ctx.rotate(-.12+.16*Math.sin(p*tau));
      ctx.fillStyle='#f9fcff';
      for (const side of [-1,1]) {
        ctx.beginPath();
        ctx.moveTo(0,1);
        ctx.quadraticCurveTo(5*side,-4-flap*6,13*side,-2-flap*8);
        ctx.quadraticCurveTo(8*side,1-flap*5,1.5*side,2.1);
        ctx.closePath();
        ctx.fill();
      }
      ctx.beginPath();
      ctx.ellipse(1.5,1,4,1.5,0,0,tau);
      ctx.fill();
      ctx.restore();
    }
  }

  function render(ctx, width, height, assets, time, moving=true) {
    const { course, cloud } = assets;
    const viewport = cover(width,height,course.width,course.height);
    ctx.drawImage(course.image,viewport.x,viewport.y,viewport.w,viewport.h);
    if (cloud) {
      ctx.save();
      ctx.beginPath();
      for (const [i,point] of sky.entries()) {
        const x = viewport.x + point[0]*viewport.w/span;
        const y = viewport.y + point[1]*viewport.h/depth;
        if (i === 0) ctx.moveTo(x,y);
        else ctx.lineTo(x,y);
      }
      ctx.closePath();
      ctx.clip();
      movingClouds(ctx,cloud,width,height,moving ? time : 7);
      ctx.restore();
    }
    ctx.save();
    ctx.translate(viewport.x,viewport.y);
    ctx.scale(viewport.w/span,viewport.h/depth);
    const sceneTime = moving ? time : 7;
    pond(ctx,sceneTime);
    drawFountain(ctx,sceneTime);
    ctx.restore();
    if (moving) flight(ctx,width,height,time);
  }

  globalThis.MGGolfMotion = { render, cover };
})();
