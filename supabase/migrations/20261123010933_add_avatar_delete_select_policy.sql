CREATE POLICY
    "Users can select their own avatar objects for deletion"
ON storage.objects
FOR SELECT
TO authenticated
USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = (SELECT auth.uid()::text)
    AND storage.allow_any_operation(
        ARRAY[
            'storage.object.delete',
            'storage.object.delete_many'
        ]
    )
);