import React from 'react';
import {Composition, Folder, Still} from 'remotion';
import {OneGesture, ONE_GESTURE_FRAMES} from './tools/OneGesture';
import {Film2, FILM2_FRAMES} from './film2/Film2';
import './brand';
import {LaunchSample, LAUNCH_SAMPLE_FRAMES} from './LaunchSample';
import {Post, PostProps} from './Post';
import {LaunchFilm, FILM_FRAMES} from './film/LaunchFilm';
import {ToolClip, CLIP_FRAMES, clips} from './clips/ToolClip';
import {GameClip, GAME_FRAMES} from './clips/GameClip';
import {Explainer, EXPLAINER_FRAMES} from './explainer/Explainer';
import {Thumbnail} from './explainer/Thumbnail';
import {ToolsFilm, TOOLS_FILM_FRAMES} from './tools/ToolsFilm';
import {CaddyFilm, CADDY_FRAMES} from './caddy/CaddyFilm';

const post: Omit<PostProps, 'layout'> = {
  kicker: 'New in 1.0.4',
  headline: 'Every file tool your Mac needs. Pay once.',
  screen: 'home',
};

export const Root: React.FC = () => (
  <>
    <Folder name="Videos">
      <Composition id="CaddyFilm" component={CaddyFilm} durationInFrames={CADDY_FRAMES} fps={30} width={1920} height={1080} defaultProps={{music: true}} />
      <Composition id="LaunchFilm2" component={Film2} durationInFrames={FILM2_FRAMES} fps={30} width={1920} height={1080} />
      <Composition id="OneGesture" component={OneGesture} durationInFrames={ONE_GESTURE_FRAMES} fps={30} width={1920} height={1080} />
      <Composition id="ToolsFilm" component={ToolsFilm} durationInFrames={TOOLS_FILM_FRAMES} fps={30} width={1920} height={1080} defaultProps={{captions: true}} />
      <Still id="ThumbHook" component={Thumbnail} width={1280} height={720} defaultProps={{variant: 'hook' as const}} />
      <Still id="ThumbTools" component={Thumbnail} width={1280} height={720} defaultProps={{variant: 'tools' as const}} />
      <Composition id="Explainer" component={Explainer} durationInFrames={EXPLAINER_FRAMES} fps={30} width={1920} height={1080} defaultProps={{music: true, voice: true}} />
      <Composition id="LaunchFilm" component={LaunchFilm} durationInFrames={FILM_FRAMES} fps={30} width={1920} height={1080} defaultProps={{captions: true}} />
      <Composition id="LaunchSample" component={LaunchSample} durationInFrames={LAUNCH_SAMPLE_FRAMES} fps={30} width={1920} height={1080} />
    </Folder>
    <Folder name="Clips">
      {clips.map((c) => (
        <Composition key={c.id} id={c.id} component={ToolClip} durationInFrames={CLIP_FRAMES} fps={30} width={1080} height={1080} defaultProps={c.props} />
      ))}
      <Composition id="ClipGaming" component={GameClip} durationInFrames={GAME_FRAMES} fps={30} width={1080} height={1080} />
    </Folder>
    <Folder name="Posts">
      <Still id="PostSquare" component={Post} width={1080} height={1080} defaultProps={{...post, layout: 'square' as const}} />
      <Still id="PostPortrait" component={Post} width={1080} height={1350} defaultProps={{...post, layout: 'portrait' as const}} />
      <Still id="PostWide" component={Post} width={1600} height={900} defaultProps={{...post, layout: 'wide' as const}} />
    </Folder>
  </>
);
